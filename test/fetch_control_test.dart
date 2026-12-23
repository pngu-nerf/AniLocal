import 'dart:async';

import 'package:anilocal/domain/fetch_protocol.dart';
import 'package:anilocal/domain/models/fetch_outcome.dart';
import 'package:anilocal/domain/models/fetch_request.dart';
import 'package:anilocal/domain/models/fetch_state.dart';
import 'package:anilocal/domain/models/series.dart';
import 'package:anilocal/domain/models/titles.dart';
import 'package:anilocal/ui/fetch_control.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_fetch_runner.dart';

/// The UI's "a fetch is running": state transitions, the two refusals (a
/// scan running, a fetch already running), Cancel, the quit hook, and the
/// arrived-unscanned bookkeeping the card's Scan verb reads.
void main() {
  FetchRequest request({int episode = 4}) => FetchRequest(
    series: const Series(seriesId: 7, titles: Titles(romaji: 'Show')),
    episode: episode,
    destination: '/d',
    scriptPath: '/s.sh',
    scriptHome: '/h',
  );

  test(
    'idle → running (with status and progress) → idle, lastRun set',
    () async {
      final runner = FakeFetchRunner()
        ..events = const [FetchStatusEvent('Copying'), FetchProgressEvent(40)]
        ..gate = Completer<void>();
      final control = FetchControl(
        runner: runner,
        scanning: ValueNotifier(false),
      );
      final seen = <FetchState>[];
      control.state.addListener(() => seen.add(control.state.value));

      final run = control.start(request(), seriesTitle: 'Show');
      await Future<void>.delayed(Duration.zero);
      expect(control.fetching.value, isTrue);
      final running = control.state.value as FetchRunning;
      expect(running.isFor(7, 4), isTrue);
      expect(running.status, 'Copying');
      expect(running.progress, 40);

      runner.gate!.complete();
      final outcome = await run;
      expect(outcome.exitCode, 0);
      expect(control.state.value, const FetchIdle());
      expect(control.fetching.value, isFalse);
      expect(control.lastRun.value?.runs.single.episode, 4);
      expect(control.lastRun.value?.runs.single.seriesTitle, 'Show');
      expect(
        seen.last,
        const FetchIdle(),
        reason: 'idle BEFORE start() returns',
      );
    },
  );

  test('refused while a scan runs', () async {
    final control = FetchControl(
      runner: FakeFetchRunner(),
      scanning: ValueNotifier(true),
    );
    expect(
      () => control.start(request(), seriesTitle: 'Show'),
      throwsA(isA<FetchBlockedByScan>()),
    );
    expect(control.fetching.value, isFalse);
  });

  test('refused while another fetch runs — one script at a time', () async {
    final runner = FakeFetchRunner()..gate = Completer<void>();
    final control = FetchControl(
      runner: runner,
      scanning: ValueNotifier(false),
    );
    final first = control.start(request(), seriesTitle: 'Show');
    await Future<void>.delayed(Duration.zero);
    expect(
      () => control.start(request(episode: 5), seriesTitle: 'Show'),
      throwsA(isA<FetchAlreadyRunning>()),
    );
    runner.gate!.complete();
    await first;
    expect(runner.requests, hasLength(1));
  });

  test('no runner: never ready, start throws', () async {
    final control = FetchControl(scanning: ValueNotifier(false));
    expect(control.available, isFalse);
    expect(
      () => control.start(request(), seriesTitle: 'Show'),
      throwsA(isA<StateError>()),
    );
  });

  test('Cancel reaches the runner; the outcome says cancelled', () async {
    final runner = FakeFetchRunner()..gate = Completer<void>();
    final control = FetchControl(
      runner: runner,
      scanning: ValueNotifier(false),
    );
    final run = control.start(request(), seriesTitle: 'Show');
    await Future<void>.delayed(Duration.zero);
    control.cancel();
    // The state says so at once, before the runner has finished stopping
    // the script — the second or two the UI shows as "Cancelling".
    expect(
      (control.state.value as FetchRunning).cancelling,
      isTrue,
      reason: 'cancelling is visible the moment Cancel is pressed',
    );
    final outcome = await run;
    expect(outcome.cancelled, isTrue);
    expect(control.state.value, const FetchIdle());
  });

  test(
    'terminate() (the quit hook) stops the runner and returns promptly',
    () async {
      final runner = FakeFetchRunner()..gate = Completer<void>();
      final control = FetchControl(
        runner: runner,
        scanning: ValueNotifier(false),
      );
      final run = control.start(request(), seriesTitle: 'Show');
      await Future<void>.delayed(Duration.zero);
      await control.terminate().timeout(const Duration(seconds: 1));
      expect(runner.terminated, 1);
      await run;
    },
  );

  test('arrivals are remembered per episode until a scan completes; a dry '
      'run remembers nothing', () async {
    final runner = FakeFetchRunner()
      ..outcome = FetchOutcome(
        startedAt: DateTime(2026),
        duration: Duration.zero,
        exitCode: 0,
        arrived: const [ArrivedFile(path: '/d/x.mkv', size: 1, isVideo: true)],
      );
    final control = FetchControl(
      runner: runner,
      scanning: ValueNotifier(false),
    );
    await control.start(request(), seriesTitle: 'Show');
    expect(control.arrivedUnscanned.value, {
      7: {4},
    });
    await control.start(request(episode: 5), seriesTitle: 'Show');
    expect(control.arrivedUnscanned.value, {
      7: {4, 5},
    });
    control.markScanned();
    expect(control.arrivedUnscanned.value, isEmpty);

    final dry = FetchRequest(
      series: const Series(seriesId: 7, titles: Titles(romaji: 'Show')),
      episode: 1,
      destination: '/d',
      scriptPath: '/s.sh',
      scriptHome: '/h',
      dryRun: true,
    );
    await control.start(dry, seriesTitle: 'Show');
    expect(control.arrivedUnscanned.value, isEmpty);
  });

  test('a run that arrived nothing remembers nothing', () async {
    final control = FetchControl(
      runner: FakeFetchRunner(),
      scanning: ValueNotifier(false),
    );
    await control.start(request(), seriesTitle: 'Show');
    expect(control.arrivedUnscanned.value, isEmpty);
  });

  group('search mode', () {
    const search = FetchRequest.search(
      destination: '/d',
      scriptPath: '/s.sh',
      scriptHome: '/h',
    );

    test('idle → searching → idle; the report is one run with no show, and '
        'nothing is marked arrived-unscanned', () async {
      final runner = FakeFetchRunner()
        ..gate = Completer<void>()
        ..outcome = FetchOutcome(
          startedAt: DateTime(2026),
          duration: Duration.zero,
          exitCode: 0,
          arrived: const [
            ArrivedFile(path: '/d/New Show/01.mkv', size: 1, isVideo: true),
          ],
        );
      final control = FetchControl(
        runner: runner,
        scanning: ValueNotifier(false),
      );
      final run = control.startSearch(search);
      await Future<void>.delayed(Duration.zero);
      expect(control.state.value, isA<FetchSearching>());
      expect(control.searching, isTrue);
      expect(control.fetching.value, isTrue, reason: 'Scan waits on it too');
      expect(control.cancelPressed, isNotNull);
      expect(runner.requests.single.isSearch, isTrue);

      runner.gate!.complete();
      await run;
      expect(control.state.value, const FetchIdle());
      expect(control.searching, isFalse);
      expect(control.cancelPressed, isNull);
      final result = control.lastRun.value!.runs.single;
      expect(result.label, 'Script search');
      expect(result.seriesId, isNull);
      expect(result.outcome.arrived, hasLength(1));
      expect(control.arrivedUnscanned.value, isEmpty);
    });

    test(
      'Cancel: the state says cancelling at once and the tab is spent',
      () async {
        final runner = FakeFetchRunner()..gate = Completer<void>();
        final control = FetchControl(
          runner: runner,
          scanning: ValueNotifier(false),
        );
        final run = control.startSearch(search);
        await Future<void>.delayed(Duration.zero);
        control.cancel();
        expect((control.state.value as FetchSearching).cancelling, isTrue);
        expect(control.cancelPressed, isNull);
        expect((await run).cancelled, isTrue);
      },
    );

    test('a button press cancels any running fetch, but not as the tail of '
        'the double-click that started it', () async {
      var now = DateTime(2026);
      final runner = FakeFetchRunner()..gate = Completer<void>();
      final control = FetchControl(
        runner: runner,
        scanning: ValueNotifier(false),
        clock: () => now,
      );
      expect(control.cancelPressed, isNull, reason: 'nothing to cancel');
      final run = control.start(request(), seriesTitle: 'Show');
      await Future<void>.delayed(Duration.zero);

      now = now.add(const Duration(milliseconds: 200));
      control.cancelPressed!();
      expect(
        (control.state.value as FetchRunning).cancelling,
        isFalse,
        reason: 'the second press of a double-click',
      );

      now = now.add(FetchControl.doubleClickGuard);
      control.cancelPressed!();
      expect((control.state.value as FetchRunning).cancelling, isTrue);
      expect(control.cancelPressed, isNull, reason: 'spent');
      expect((await run).cancelled, isTrue);
    });

    test(
      'one script at a time, in both directions; never during a scan',
      () async {
        final runner = FakeFetchRunner()..gate = Completer<void>();
        final scanning = ValueNotifier(false);
        final control = FetchControl(runner: runner, scanning: scanning);
        final run = control.startSearch(search);
        await Future<void>.delayed(Duration.zero);
        expect(
          () => control.start(request(), seriesTitle: 'Show'),
          throwsA(isA<FetchAlreadyRunning>()),
        );
        expect(
          () => control.startSearch(search),
          throwsA(isA<FetchAlreadyRunning>()),
        );
        runner.gate!.complete();
        await run;
        scanning.value = true;
        expect(
          () => control.startSearch(search),
          throwsA(isA<FetchBlockedByScan>()),
        );
      },
    );
  });
}
