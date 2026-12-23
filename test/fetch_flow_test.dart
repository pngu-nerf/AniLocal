import 'dart:async';
import 'dart:io';

import 'package:anilocal/domain/fetch_script.dart';
import 'package:anilocal/domain/models/episode.dart';
import 'package:anilocal/domain/models/fetch_outcome.dart';
import 'package:anilocal/domain/models/fetch_report.dart';
import 'package:anilocal/domain/models/fetch_settings.dart';
import 'package:anilocal/domain/models/series.dart';
import 'package:anilocal/domain/models/sync_control.dart';
import 'package:anilocal/domain/models/sync_summary.dart';
import 'package:anilocal/domain/models/titles.dart';
import 'package:anilocal/ui/fetch/fetch_flow.dart';
import 'package:anilocal/ui/fetch/fetch_report_dialog.dart';
import 'package:anilocal/ui/fetch_control.dart';
import 'package:anilocal/ui/library/series_card.dart';
import 'package:anilocal/ui/library_screen.dart';
import 'package:anilocal/ui/library_services.dart';
import 'package:anilocal/ui/routes.dart';
import 'package:anilocal/ui/series_detail_screen.dart';
import 'package:anilocal/ui/theme/xp_theme.dart';
import 'package:anilocal/ui/theme/xp_widgets.dart';
import 'package:anilocal/ui/widgets/fetch_output_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_fetch_runner.dart';
import 'support/fake_library_repository.dart';
import 'support/finders.dart';
import 'support/library_services.dart';
import 'support/recorder_settings.dart';
import 'support/shell_harness.dart';

/// Fetch, end to end through the real library screen with a FAKE runner: the
/// card offers Fetch where the next episode is missing, a press runs the
/// script with the right facts, the report shows what arrived (loud about a
/// non-video), "Scan and close" scans, and until then the card says Scan.
/// Plus the two refusals: a changed script, and a scan in progress.

const _script = '/Users/me/fetch.sh';
const _hash = 'abcdef0123456789abcdef0123456789';
const _manifest = ScriptManifest(
  path: _script,
  sha256: _hash,
  text: '#!/bin/sh\necho hi\n',
  permissions: [],
  isExecutable: true,
);

const _searchManifest = ScriptManifest(
  path: _script,
  sha256: _hash,
  text: '#!/bin/sh\n# anilocal: mode search\necho hi\n',
  permissions: [],
  isExecutable: true,
  searchMode: true,
);

const _searchTooltip =
    'Run your Fetch script in search mode (opens a terminal)';

const _show = Series(
  seriesId: 7,
  titles: Titles(romaji: 'Dragon Ball', english: 'Dragon Ball'),
  format: 'TV',
  episodeCount: 12,
);

List<Episode> _owned() => [
  for (var i = 1; i <= 2; i++)
    Episode(
      number: i,
      fileRef: '/lib/Dragon Ball/DB - 0$i.mkv',
      seriesId: 7,
      anchoredNumber: i,
      watched: true,
    ),
];

class _Rig {
  _Rig({
    String approvedHash = _hash,
    bool ready = true,
    List<Episode>? episodes,
    bool search = false,
    bool declaresSearch = true,
    ScriptManifest? manifest,
  }) {
    repo = FakeLibraryRepository(
      series: const [_show],
      folders: ['/lib'],
      episodes: {7: episodes ?? _owned()},
    );
    runner = FakeFetchRunner(
      manifests: {
        _script:
            manifest ??
            (search && declaresSearch ? _searchManifest : _manifest),
      },
    );
    settings = RecorderSettings(
      fetch: ready
          ? FetchSettings(
              scriptPath: _script,
              approvedHash: approvedHash,
              destination: '/lib',
              fenceEnabled: false,
              searchMode: search,
            )
          : FetchSettings.defaults,
    );
    services = testLibraryServices(
      repo,
      fetchRunner: runner,
      fetchClock: () => now,
      settings: settings,
    );
  }

  /// The fetch control's clock, stepped by [pastDoubleClick].
  DateTime now = DateTime(2026);

  /// A press on a Cancel that sits where the Fetch button was counts only
  /// once the double-click guard has passed.
  void pastDoubleClick() => now = now.add(FetchControl.doubleClickGuard);

  late final FakeLibraryRepository repo;
  late final FakeFetchRunner runner;
  late final RecorderSettings settings;
  late final LibraryServices services;
  int scans = 0;

  Future<SyncSummary> scan(
    void Function() onDiscovered, {
    void Function(SyncProgress)? onProgress,
    SyncCancellation? cancellation,
  }) async {
    scans++;
    return const SyncSummary(
      filesScanned: 2,
      unchanged: 2,
      processed: 0,
      removed: 0,
      matched: 2,
      unmatched: 0,
      errored: 0,
      lookupsBySource: {},
    );
  }

  Widget app(ShellHarness h) => h.app(
    home: LibraryScreen(
      services: services,
      onScan: scan,
      accessIssues: ValueNotifier<List<String>>(const []),
      missingFolders: ValueNotifier<List<String>>(const []),
      missingFolderPaths: ValueNotifier<Set<String>>(const {}),
    ),
  );
}

Future<void> _pump(WidgetTester tester, _Rig rig) async {
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(rig.app(ShellHarness()));
  await tester.pumpAndSettle();
}

Finder _strip(String text) =>
    find.descendant(of: find.byType(ActionStrip), matching: find.text(text));

void main() {
  group('the card', () {
    testWidgets('offers Fetch for the missing next episode when a script is '
        'ready, and nothing when it is not', (tester) async {
      await _pump(tester, _Rig());
      expect(_strip('Fetch: Ep 3'), findsOneWidget);
    });

    testWidgets('no script set up: no strip at all', (tester) async {
      await _pump(tester, _Rig(ready: false));
      expect(find.byType(ActionStrip), findsNothing);
    });
  });

  group('pressing Fetch', () {
    testWidgets('runs the script with the facts, shows the report, and '
        '"Scan and close" scans; until then the card says Scan', (
      tester,
    ) async {
      final rig = _Rig()
        ..runner.outcome = FetchOutcome(
          startedAt: DateTime(2026, 10, 26),
          duration: const Duration(seconds: 3),
          exitCode: 0,
          stdoutTail: const ['copied'],
          arrived: const [
            ArrivedFile(
              path: '/lib/Dragon Ball/DB - 03.mkv',
              size: 700,
              isVideo: true,
            ),
            ArrivedFile(
              path: '/lib/Dragon Ball/readme.txt',
              size: 9,
              isVideo: false,
            ),
          ],
        );
      await _pump(tester, rig);
      await tester.tap(_strip('Fetch: Ep 3'));
      await tester.pumpAndSettle();

      final request = rig.runner.requests.single;
      expect(request.episode, 3);
      expect(request.series?.seriesId, 7);
      expect(request.terminal, isFalse, reason: 'the script did not ask');
      expect(request.destination, '/lib');
      expect(request.scriptPath, _script);
      expect(request.showDirectory, '/lib/Dragon Ball');
      expect(request.filesPresent, hasLength(2));
      expect(request.dryRun, isFalse);

      // The report: title, the run line, the loud non-video flag, the file
      // rows, the output with its warning.
      expect(findXpLabel('Fetch finished'), findsOneWidget);
      expect(find.text('Dragon Ball · Episode 3'), findsOneWidget);
      expect(find.text('Exit 0 after 3s.'), findsOneWidget);
      expect(find.textContaining('not video or subtitles'), findsOneWidget);
      expect(find.text('readme.txt — not a video'), findsOneWidget);
      expect(find.text('DB - 03.mkv'), findsOneWidget);
      expect(find.text('copied'), findsOneWidget);
      expect(find.text(kFetchOutputWarning), findsOneWidget);

      // Close WITHOUT scanning: the card offers Scan, never a second Fetch.
      await tester.tap(findXpLabel('Close without scanning'));
      await tester.pumpAndSettle();
      expect(rig.scans, 0);
      expect(_strip('Scan'), findsOneWidget);
      expect(_strip('Fetch: Ep 3'), findsNothing);

      // Pressing Scan runs the page's scan; a completed scan clears the
      // arrivals, and with no new episode in the fake the card offers Fetch
      // again.
      await tester.tap(_strip('Scan'));
      await tester.pumpAndSettle();
      expect(rig.scans, 1);
      expect(_strip('Fetch: Ep 3'), findsOneWidget);
    });

    testWidgets('a script that declares "# anilocal: terminal" is run in '
        'one — for the same episode, with the same facts', (tester) async {
      final rig = _Rig(
        manifest: const ScriptManifest(
          path: _script,
          sha256: _hash,
          text: '#!/bin/sh\n# anilocal: terminal\necho hi\n',
          permissions: [],
          isExecutable: true,
          terminal: true,
        ),
      );
      await _pump(tester, rig);
      await tester.tap(_strip('Fetch: Ep 3'));
      await tester.pumpAndSettle();
      final request = rig.runner.requests.single;
      expect(request.terminal, isTrue);
      expect(request.isSearch, isFalse);
      expect(request.episode, 3);
      expect(request.series?.seriesId, 7);
    });

    testWidgets('"Scan and close" runs the scan', (tester) async {
      final rig = _Rig()
        ..runner.outcome = FetchOutcome(
          startedAt: DateTime(2026),
          duration: Duration.zero,
          exitCode: 0,
          arrived: const [
            ArrivedFile(path: '/lib/x.mkv', size: 1, isVideo: true),
          ],
        );
      await _pump(tester, rig);
      await tester.tap(_strip('Fetch: Ep 3'));
      await tester.pumpAndSettle();
      await tester.tap(findXpLabel('Scan and close'));
      await tester.pumpAndSettle();
      expect(rig.scans, 1);
      expect(find.byType(ActionStrip), findsOneWidget);
    });

    XpButton buttonOf(WidgetTester tester, String label) =>
        tester.widget<XpButton>(
          find.ancestor(
            of: findXpLabel(label),
            matching: find.byType(XpButton),
          ),
        );

    testWidgets('a cancelled run that left nothing offers only Close, and the '
        'card still offers Fetch', (tester) async {
      final rig = _Rig()
        ..runner.outcome = FetchOutcome(
          startedAt: DateTime(2026),
          duration: const Duration(seconds: 2),
          exitCode: -15,
          cancelled: true,
        );
      await _pump(tester, rig);
      await tester.tap(_strip('Fetch: Ep 3'));
      await tester.pumpAndSettle();
      expect(find.text('Cancelled after 2s.'), findsOneWidget);
      expect(findXpLabel('Scan and close'), findsNothing);
      expect(findXpLabel('Close without scanning'), findsNothing);
      expect(buttonOf(tester, 'Close').lit, isTrue);
      await tester.tap(findXpLabel('Close'));
      await tester.pumpAndSettle();
      expect(rig.scans, 0);
      expect(_strip('Fetch: Ep 3'), findsOneWidget, reason: 'nothing arrived');
    });

    testWidgets('a failed run that left nothing offers only Close', (
      tester,
    ) async {
      final rig = _Rig()
        ..runner.outcome = FetchOutcome(
          startedAt: DateTime(2026),
          duration: const Duration(seconds: 1),
          exitCode: 1,
          stderrTail: const ['no such host'],
        );
      await _pump(tester, rig);
      await tester.tap(_strip('Fetch: Ep 3'));
      await tester.pumpAndSettle();
      expect(find.text('Exit 1 after 1s.'), findsOneWidget);
      expect(findXpLabel('Scan and close'), findsNothing);
      expect(findXpLabel('Close'), findsOneWidget);
    });

    testWidgets('a cancelled run that left a file: Scan offered but unlit, '
        'Close lit, the file flagged as possibly incomplete', (tester) async {
      final rig = _Rig()
        ..runner.outcome = FetchOutcome(
          startedAt: DateTime(2026),
          duration: const Duration(seconds: 9),
          exitCode: -15,
          cancelled: true,
          arrived: const [
            ArrivedFile(
              path: '/lib/Dragon Ball/DB - 03.mkv',
              size: 300,
              isVideo: true,
            ),
          ],
        );
      await _pump(tester, rig);
      await tester.tap(_strip('Fetch: Ep 3'));
      await tester.pumpAndSettle();
      expect(find.textContaining('may be incomplete'), findsOneWidget);
      expect(buttonOf(tester, 'Scan and close').lit, isFalse);
      expect(buttonOf(tester, 'Close without scanning').lit, isTrue);
      await tester.tap(findXpLabel('Close without scanning'));
      await tester.pumpAndSettle();
      expect(
        _strip('Scan'),
        findsOneWidget,
        reason: 'the arrival is remembered',
      );
    });

    testWidgets('muted: no loud flag for a non-video arrival', (tester) async {
      final rig = _Rig()
        ..runner.outcome = FetchOutcome(
          startedAt: DateTime(2026),
          duration: Duration.zero,
          exitCode: 0,
          arrived: const [
            ArrivedFile(path: '/lib/readme.txt', size: 9, isVideo: false),
          ],
        );
      rig.settings.fetch = rig.settings.fetch.copyWith(muteNonVideo: true);
      await _pump(tester, rig);
      await tester.tap(_strip('Fetch: Ep 3'));
      await tester.pumpAndSettle();
      expect(find.textContaining('not video or subtitles'), findsNothing);
      expect(
        find.text('readme.txt — not a video'),
        findsOneWidget,
        reason: 'the row still says what it is; only the banner is muted',
      );
    });

    testWidgets('a script changed since approval: no run, approval cleared, '
        'the user is told', (tester) async {
      final rig = _Rig(approvedHash: 'stale');
      await _pump(tester, rig);
      await tester.tap(_strip('Fetch: Ep 3'));
      await tester.pumpAndSettle();
      expect(rig.runner.requests, isEmpty);
      expect(rig.settings.writes, contains('fetchScript=$_script:'));
      expect(
        find.text('The fetch script changed. Review it in Settings › Scripts.'),
        findsOneWidget,
      );
    });

    testWidgets('refused while a scan runs', (tester) async {
      final rig = _Rig();
      await _pump(tester, rig);
      rig.services.scan.begin();
      // Timed pumps, not pumpAndSettle: the header's spinner animates for
      // as long as the scan "runs", and settle would wait on it forever.
      await tester.pump();
      await tester.tap(_strip('Fetch: Ep 3'), warnIfMissed: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(rig.runner.requests, isEmpty);
      expect(find.textContaining('A scan is running'), findsOneWidget);
      rig.services.scan.end();
      await tester.pumpAndSettle();
    });

    testWidgets('while it runs: the card says Fetching, the header spins and '
        'Scan waits; a Scan press is queued and runs when the fetch ends', (
      tester,
    ) async {
      final rig = _Rig()..runner.gate = Completer<void>();
      await _pump(tester, rig);
      await tester.tap(_strip('Fetch: Ep 3'));
      await tester.pump();
      await tester.pump();
      expect(rig.services.fetching.value, isTrue);
      expect(_strip('Fetching…'), findsOneWidget);
      expect(find.byTooltip('Wait for the fetch to finish'), findsOneWidget);
      // The header's Scan is disabled; the page's own scan request is queued.
      final state = tester.state(find.byType(LibraryScreen)) as dynamic;
      // ignore: avoid_dynamic_calls
      unawaited(state.debugScan() as Future<void>);
      await tester.pump();
      expect(rig.scans, 0);
      expect(find.textContaining('A fetch is running'), findsOneWidget);
      rig.runner.gate!.complete();
      await tester.pumpAndSettle();
      expect(rig.scans, 1, reason: 'the queued scan ran when the fetch ended');
    });

    testWidgets('pressing the card\'s strip again cancels — but not as the '
        'second press of a double-click', (tester) async {
      final rig = _Rig()..runner.gate = Completer<void>();
      await _pump(tester, rig);
      await tester.tap(_strip('Fetch: Ep 3'));
      await tester.pump();
      await tester.pump();
      await tester.tap(_strip('Fetching…'));
      await tester.pump();
      expect(
        rig.services.fetch.lastRun.value,
        isNull,
        reason: 'a double-click',
      );
      expect(_strip('Fetching…'), findsOneWidget);

      rig.pastDoubleClick();
      await tester.tap(_strip('Fetching…'));
      await tester.pumpAndSettle();
      expect(
        rig.services.fetch.lastRun.value!.runs.single.outcome.cancelled,
        isTrue,
      );
      expect(rig.services.fetching.value, isFalse);
    });

    testWidgets('the header carries Cancel for an episode fetch too, with no '
        'search mode declared', (tester) async {
      final rig = _Rig()..runner.gate = Completer<void>();
      await _pump(tester, rig);
      expect(find.byTooltip('Stop the running Fetch script'), findsNothing);
      await tester.tap(_strip('Fetch: Ep 3'));
      await tester.pump();
      await tester.pump();
      rig.pastDoubleClick();
      await tester.tap(find.byTooltip('Stop the running Fetch script'));
      await tester.pumpAndSettle();
      expect(
        rig.services.fetch.lastRun.value!.runs.single.outcome.cancelled,
        isTrue,
      );
      expect(find.byTooltip('Stop the running Fetch script'), findsNothing);
    });
  });

  group('the header\'s Script tab (search mode)', () {
    testWidgets('absent unless the approved script declared the mode', (
      tester,
    ) async {
      await _pump(tester, _Rig());
      expect(find.byTooltip(_searchTooltip), findsNothing);
      expect(findXpLabel('Script'), findsNothing);
    });

    testWidgets('present, left of Scan; a press runs the script with NO show '
        'and the report lists what arrived', (tester) async {
      final rig = _Rig(search: true)
        ..runner.outcome = FetchOutcome(
          startedAt: DateTime(2026),
          duration: Duration.zero,
          exitCode: 0,
          arrived: const [
            ArrivedFile(path: '/lib/New Show/01.mkv', size: 1, isVideo: true),
          ],
        );
      await _pump(tester, rig);
      expect(rig.services.fetch.searchReady.value, isTrue);
      final tab = find.byTooltip(_searchTooltip);
      expect(tab, findsOneWidget);
      expect(
        tester.getCenter(tab).dx,
        lessThan(tester.getCenter(find.byTooltip('Scan library folders')).dx),
      );

      await tester.tap(tab);
      await tester.pumpAndSettle();
      final request = rig.runner.requests.single;
      expect(request.isSearch, isTrue);
      expect(request.series, isNull);
      expect(request.episode, isNull);
      expect(request.destination, '/lib');
      expect(request.scriptPath, _script);

      expect(find.text('Script search'), findsOneWidget);
      expect(find.textContaining('01.mkv'), findsWidgets);
      await tester.tap(findXpLabel('Scan and close'));
      await tester.pumpAndSettle();
      expect(rig.scans, 1);
    });

    testWidgets('while its terminal is open the tab is Cancel, Scan waits, '
        'and the cards offer no second script run', (tester) async {
      final rig = _Rig(search: true)..runner.gate = Completer<void>();
      await _pump(tester, rig);
      await tester.tap(find.byTooltip(_searchTooltip));
      await tester.pump();
      await tester.pump();
      expect(rig.services.fetch.searching, isTrue);
      expect(find.byTooltip(_searchTooltip), findsNothing);
      expect(find.byTooltip('Wait for the fetch to finish'), findsOneWidget);
      final cancel = find.byTooltip('Stop the running Fetch script');
      expect(cancel, findsOneWidget);

      rig.pastDoubleClick();
      await tester.tap(cancel);
      await tester.pumpAndSettle();
      expect(rig.services.fetch.searching, isFalse);
      expect(rig.services.fetching.value, isFalse);
      // Cancelled with nothing arrived: the report offers only Close.
      expect(findXpLabel('Scan and close'), findsNothing);
    });

    testWidgets('a script that no longer declares the mode is not run that '
        'way, and the tab goes', (tester) async {
      // Settings remember a declaration the file (same hash, in this fake)
      // does not make: the press re-reads the file and refuses.
      final rig = _Rig(search: true, declaresSearch: false);
      await _pump(tester, rig);
      await tester.tap(find.byTooltip(_searchTooltip));
      await tester.pumpAndSettle();
      expect(rig.runner.requests, isEmpty);
      expect(
        find.textContaining('does not declare search mode'),
        findsOneWidget,
      );
      expect(find.byTooltip(_searchTooltip), findsNothing);
    });

    testWidgets('a script changed since approval: no run, approval cleared', (
      tester,
    ) async {
      final rig = _Rig(search: true, approvedHash: 'somethingelse');
      await _pump(tester, rig);
      await tester.tap(find.byTooltip(_searchTooltip));
      await tester.pumpAndSettle();
      expect(rig.runner.requests, isEmpty);
      expect(rig.settings.fetch.approvedHash, isNull);
    });
  });

  group('the show page', () {
    Episode ep(
      int n, {
      bool watched = false,
      Duration resume = Duration.zero,
    }) => Episode(
      number: n,
      fileRef: '/lib/Dragon Ball/DB - 0$n.mkv',
      seriesId: 7,
      anchoredNumber: n,
      watched: watched,
      resumePosition: resume,
    );

    Future<int?> pumpPage(WidgetTester tester, _Rig rig) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ShellHarness().app(
          home: SeriesDetailScreen(
            series: _show,
            services: rig.services,
            header: HeaderHooks(onScan: () async {}, onUnmatched: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final state = tester.state(find.byType(SeriesDetailScreen)) as dynamic;
      // ignore: avoid_dynamic_calls
      return state.debugStandingFetch as int?;
    }

    testWidgets('nothing watched: the standing Fetch alone, for the first '
        'missing episode', (tester) async {
      final rig = _Rig(episodes: [ep(1), ep(2)]);
      expect(await pumpPage(tester, rig), 3);
      expect(findXpLabel('Fetch: Episode 3'), findsOneWidget);
      expect(findXpLabel('Play next: Episode 1'), findsNothing);
    });

    testWidgets('beside Continue; never twice beside a Fetch block', (
      tester,
    ) async {
      final rig = _Rig(
        episodes: [
          ep(1, watched: true),
          ep(2, resume: const Duration(minutes: 5)),
        ],
      );
      expect(await pumpPage(tester, rig), 3);
      expect(findXpLabel('Continue: Episode 2'), findsOneWidget);
      expect(findXpLabel('Fetch: Episode 3'), findsOneWidget);

      final fetchBlock = _Rig(); // 1–2 watched: the block itself is Fetch 3
      expect(await pumpPage(tester, fetchBlock), isNull);
      expect(findXpLabel('Fetch: Episode 3'), findsOneWidget);
    });

    testWidgets('no script set up: no standing Fetch', (tester) async {
      final rig = _Rig(ready: false, episodes: [ep(1), ep(2)]);
      expect(await pumpPage(tester, rig), isNull);
      expect(findXpLabel('Fetch: Episode 3'), findsNothing);
    });
  });

  group('showDirectoryIn', () {
    test(
      'the show folder inside the destination, or the destination itself',
      () {
        expect(
          showDirectoryIn('/lib', ['/other/x.mkv', '/lib/Show/ep1.mkv']),
          '/lib/Show',
        );
        expect(showDirectoryIn('/lib', ['/lib/ep1.mkv']), '/lib');
        expect(showDirectoryIn('/lib', ['/other/ep1.mkv']), isNull);
        expect(showDirectoryIn('/lib', const []), isNull);
      },
    );
  });

  group('the report dialog on its own', () {
    testWidgets('Delete refuses the file the player has open; deletes another '
        'after confirming', (tester) async {
      // Sync I/O only: a widget test runs under a fake clock where real
      // async file operations never complete unless wrapped in runAsync.
      final dir = Directory.systemTemp.createTempSync('fetch-report');
      addTearDown(() => dir.deleteSync(recursive: true));
      final gone = File('${dir.path}/gone.mkv')..writeAsStringSync('x');
      final playing = '${dir.path}/playing.mkv';
      File(playing).writeAsStringSync('y');
      final report = FetchReport(
        finishedAt: DateTime(2026),
        runs: [
          FetchRunResult(
            seriesId: 7,
            seriesTitle: 'Show',
            episode: 3,
            outcome: FetchOutcome(
              startedAt: DateTime(2026),
              duration: Duration.zero,
              exitCode: 0,
              arrived: [
                ArrivedFile(path: gone.path, size: 1, isVideo: true),
                ArrivedFile(path: playing, size: 1, isVideo: true),
              ],
            ),
          ),
        ],
      );
      final deleted = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: XpTheme.data(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showFetchReport(
                context,
                report,
                muteNonVideo: false,
                openFile: playing,
                onDeleted: deleted.add,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final deletes = find.byTooltip('Delete');
      expect(deletes, findsOneWidget, reason: 'one deletable, one playing');
      expect(find.byTooltip('Playing now — stop it first'), findsOneWidget);
      await tester.tap(deletes);
      await tester.pumpAndSettle();
      expect(findXpLabel('Delete this file?'), findsOneWidget);
      expect(find.textContaining(gone.path), findsWidgets);
      // The dialog deletes with real async I/O, so this tap runs under
      // runAsync, where the fake clock yields to real futures.
      await tester.runAsync(() async {
        await tester.tap(findXpLabel('Delete file'));
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();
      expect(gone.existsSync(), isFalse);
      expect(File(playing).existsSync(), isTrue);
      expect(deleted, [gone.path]);
      expect(find.text('gone.mkv'), findsNothing);
    });
  });
}
