import 'dart:async';

import 'package:anilocal/domain/models/episode.dart';
import 'package:anilocal/domain/models/series.dart';
import 'package:anilocal/domain/models/source_descriptor.dart';
import 'package:anilocal/domain/models/titles.dart';
import 'package:anilocal/domain/watch_order.dart';
import 'package:anilocal/ui/routes.dart';
import 'package:anilocal/ui/series_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_library_repository.dart';
import 'support/library_services.dart';
import 'support/shell_harness.dart';

/// The detail page's FIRST FRAME.
///
/// The route is handed a complete [Series] — title, cover, meta — so none of
/// that should wait on the database. Only the episode list has to. These pin
/// that the hero paints while the episode query is still outstanding, and that
/// the page asks the data layer for as little as it can.

Series _series() => const Series(
  seriesId: 7,
  titles: Titles(romaji: 'Dragon Ball', native: 'ドラゴンボール'),
);

/// Episodes 1–3, with 1 and 2 watched — so "next" is unambiguously episode 3.
List<Episode> _episodes() => [
  for (var i = 1; i <= 3; i++)
    Episode(
      number: i,
      fileRef: '/tmp/ep$i.mkv',
      seriesId: 7,
      anchoredNumber: i,
      watched: i <= 2,
    ),
];

/// The show page's repository: three episodes on series 7 unless a test
/// supplies its own. `furthestWatched` is derived from the episodes' watched
/// flags (furthest watched is 2, so the action is Next at anchor 3).
FakeLibraryRepository _repo({
  Completer<List<Episode>>? episodesCompleter,
  List<Episode>? episodes,
}) => FakeLibraryRepository(
  series: [_series()],
  episodes: {7: episodes ?? _episodes()},
  episodesCompleter: episodesCompleter,
);

Widget _app(FakeLibraryRepository repo) {
  final h = ShellHarness();
  return h.app(
    home: SeriesDetailScreen(
      series: _series(),
      services: testLibraryServices(repo, metadata: [], skip: []),
      header: const HeaderHooks(onScan: _noScan, onUnmatched: _noop),
    ),
  );
}

Future<void> _noScan() async {}
void _noop() {}

void main() {
  _settingsFromShowPageTests();
  testWidgets('the hero paints on the FIRST frame, while the episode query is '
      'still outstanding', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // episodesFor never completes during this test: the DB is "still thinking".
    final pending = Completer<List<Episode>>();
    addTearDown(() => pending.complete(const []));
    await tester.pumpWidget(_app(_repo(episodesCompleter: pending)));
    await tester.pump();

    expect(
      find.text('Dragon Ball'),
      findsWidgets,
      reason:
          'the title comes from the Series the route was handed — it must '
          'not wait on the database',
    );
    expect(find.text('ドラゴンボール'), findsWidgets);
    // …and the episode list is honestly still loading.
    expect(find.byType(CircularProgressIndicator), findsWidgets);
  });

  testWidgets('the page does NOT rebuild the whole library to find its own '
      'next episode', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repo = _repo();
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();

    expect(
      repo.calls,
      contains('furthestWatched'),
      reason:
          'the page reads ONE indexed watch-state fact beside its episode '
          'list; it never loads the whole library for one entry',
    );
    expect(repo.calls, isNot(contains('snapshot')));
  });

  testWidgets('the derived action is the shared rule over the same inputs', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repo = _repo();
    // Furthest watched is 2, so the rule says Next at anchor 3.
    final expected = episodeActionFor(
      series: _series(),
      furthestWatched: await repo.furthestWatched(7),
      present: _episodes(),
      hidden: const {},
    );
    repo.calls.clear();

    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();

    final state = tester.state(find.byType(SeriesDetailScreen));
    final derived = (state as dynamic).debugAction as EpisodeAction?;
    expect(derived, isNotNull);
    expect(derived, expected);
    expect(derived!.verb, ActionVerb.next);
    expect(derived.episode, 3);
    expect(derived.target?.watched, isFalse);
  });

  group('the derivation follows the rule across its branches', () {
    // furthest WATCHED anchor -> the episode at anchor+1 when it is in hand;
    // nothing watched -> a part-watched episode, else nothing. These drive the
    // branches through the real screen.
    Future<EpisodeAction?> derived(
      WidgetTester tester,
      List<Episode> eps,
    ) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(_app(_repo(episodes: eps)));
      await tester.pumpAndSettle();
      final state = tester.state(find.byType(SeriesDetailScreen));
      return (state as dynamic).debugAction as EpisodeAction?;
    }

    Episode ep(int n, {bool watched = false}) => Episode(
      number: n,
      fileRef: '/tmp/ep$n.mkv',
      seriesId: 7,
      anchoredNumber: n,
      watched: watched,
    );

    testWidgets('nothing watched -> no next (a series never started)', (
      tester,
    ) async {
      expect(await derived(tester, [ep(1), ep(2), ep(3)]), isNull);
    });

    testWidgets('caught up with no Fetch configured -> nothing', (
      tester,
    ) async {
      // The show has no episode count here, so there is no window past the
      // highest owned episode: nothing is missing, nothing to offer.
      final all = [ep(1, watched: true), ep(2, watched: true)];
      expect(await derived(tester, all), isNull);
    });

    testWidgets('resolves from the FURTHEST watched, not the first gap', (
      tester,
    ) async {
      // Watched 1 and 3 (2 skipped): furthest is 3, so next is 4 — NOT 2.
      final eps = [ep(1, watched: true), ep(2), ep(3, watched: true), ep(4)];
      final next = await derived(tester, eps);
      expect(next?.episode, 4);
      expect(next?.target?.anchoredNumber, 4);
    });

    testWidgets('no episode after the furthest watched -> no next', (
      tester,
    ) async {
      expect(await derived(tester, [ep(1), ep(2, watched: true)]), isNull);
    });
  });
}

void _settingsFromShowPageTests() {
  testWidgets('Settings opened FROM the show page lists the sources', (
    tester,
  ) async {
    // The show page built its own SettingsDialogActions and left the two
    // source lists at their empty defaults, so Settings › Sources rendered
    // EMPTY from two of the window's three entry points. This drives the real
    // shell header (the ⚙ lives there), opens Settings from the show page, and
    // looks for a source by name.
    tester.view.physicalSize = const Size(1200, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = _repo();
    final shell = ShellHarness();
    await tester.pumpWidget(
      shell.app(
        home: SeriesDetailScreen(
          series: _series(),
          services: testLibraryServices(
            repo,
            metadata: [
              SourceDescriptor(token: 'kitsu', displayName: 'Kitsu Probe'),
            ],
            skip: [
              SourceDescriptor(
                token: 'chapters',
                displayName: 'Chapters Probe',
              ),
            ],
          ),
          header: const HeaderHooks(onScan: _noScan, onUnmatched: _noop),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    // One tab carries both provider lists.
    await tester.tap(find.text('Sources'));
    await tester.pumpAndSettle();
    expect(
      find.text('Kitsu Probe'),
      findsOneWidget,
      reason: 'metadata list populated',
    );
    expect(
      find.text('Chapters Probe'),
      findsOneWidget,
      reason: 'skip list populated',
    );
  });
}
