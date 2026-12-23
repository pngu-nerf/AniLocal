import 'package:flutter/foundation.dart';

import '../domain/fetch_cancellation.dart';
import '../domain/fetch_protocol.dart';
import '../domain/fetch_runner.dart';
import '../domain/models/fetch_outcome.dart';
import '../domain/models/fetch_report.dart';
import '../domain/models/fetch_request.dart';
import '../domain/models/fetch_state.dart';

/// The one place the UI holds "a fetch is running" — the mirror of
/// `ScanControl` for the other library operation. App-lifetime; owned by
/// `_AppLifetime` and handed to every screen through `LibraryServices`.
///
/// Scanning and fetching are SEPARATE states on purpose: a fetch is not a
/// scan and must not render as one. They share the widgets that need only
/// "busy" (the header spinner, the wait tooltip, the disable logic) and
/// refuse each other: [start] throws [FetchBlockedByScan] while a scan runs,
/// and the library's scan waits while this runs.
class FetchControl {
  FetchControl({
    this.runner,
    required this.scanning,
    this.clock = DateTime.now,
  });

  /// The time source: a test steps it past [doubleClickGuard].
  final DateTime Function() clock;

  /// How long after a fetch starts a press on the button that started it is
  /// taken for the tail of a double-click rather than a Cancel.
  ///
  /// ASSUMPTION: a double-click's second press lands within half a second
  /// (the OS default is at or under that), and nobody means to cancel a
  /// script that has run for less. The Fetch button turns into its own
  /// Cancel in place, so without this a double-click starts and kills.
  static const Duration doubleClickGuard = Duration(milliseconds: 500);

  /// Null when this build has no runner (tests): Fetch is never ready.
  final FetchRunner? runner;

  /// The scan flag, so a fetch is refused while a scan runs.
  final ValueListenable<bool> scanning;

  /// What is running, with the script's reported status and progress.
  final ValueNotifier<FetchState> state = ValueNotifier(const FetchIdle());

  /// True while a fetch runs — the flag the headers disable Scan on.
  final ValueNotifier<bool> fetching = ValueNotifier(false);

  /// The last completed run, for the end-of-run dialog and Settings ›
  /// Scripts › Last run. In memory for the app's lifetime.
  final ValueNotifier<FetchReport?> lastRun = ValueNotifier(null);

  /// Episodes (per series) for which files ARRIVED but no scan has run yet.
  /// The card shows "Scan" for these instead of "Fetch", so a second
  /// download cannot be triggered and nothing is claimed about the file.
  final ValueNotifier<Map<int, Set<int>>> arrivedUnscanned = ValueNotifier(
    const {},
  );

  /// Whether the header offers the Script tab: an approved script that
  /// declared search mode, a destination that is still a library folder, and
  /// a platform that can open a terminal. LIVE, and written by the library
  /// page from each reload (it already reads the settings and the folders) —
  /// the same arrangement as `unmatchedCount`, so the show page and the
  /// player read one answer rather than a push-time copy.
  final ValueNotifier<bool> searchReady = ValueNotifier(false);

  FetchCancellation? _cancellation;

  bool get available => runner != null;

  /// A search-mode run is live (its terminal window is open).
  bool get searching => state.value is FetchSearching;

  /// Run the script in SEARCH mode — a terminal window, no show named. The
  /// same refusals and the same one-at-a-time rule as [start]; the report
  /// carries one run with no show, and nothing is marked arrived-unscanned
  /// (no card knows which show the files belong to until a scan reads them).
  Future<FetchOutcome> startSearch(FetchRequest request) async {
    assert(request.isSearch);
    final r = runner;
    if (r == null) throw StateError('no fetch runner in this build');
    if (scanning.value) throw const FetchBlockedByScan();
    if (state.value is! FetchIdle) throw const FetchAlreadyRunning();
    final cancellation = _cancellation = FetchCancellation();
    state.value = FetchSearching(startedAt: clock());
    fetching.value = true;
    try {
      final outcome = await r.run(
        request,
        onEvent: (_) {},
        cancellation: cancellation,
      );
      lastRun.value = FetchReport(
        runs: [FetchRunResult.search(outcome: outcome)],
        finishedAt: DateTime.now(),
      );
      return outcome;
    } finally {
      _cancellation = null;
      state.value = const FetchIdle();
      fetching.value = false;
    }
  }

  /// Run the script for one episode. Refuses while a scan or another fetch
  /// runs (one library operation at a time). The state returns to idle BEFORE
  /// this completes, so a caller that opens the report and offers "Scan and
  /// close" finds the scan guard open.
  Future<FetchOutcome> start(
    FetchRequest request, {
    required String seriesTitle,
  }) async {
    final r = runner;
    final series = request.series;
    final episode = request.episode;
    if (r == null) throw StateError('no fetch runner in this build');
    if (series == null || episode == null) {
      throw ArgumentError('a search request goes through startSearch');
    }
    if (scanning.value) throw const FetchBlockedByScan();
    if (state.value is! FetchIdle) throw const FetchAlreadyRunning();
    final cancellation = _cancellation = FetchCancellation();
    state.value = FetchRunning(
      seriesId: series.seriesId,
      episode: episode,
      startedAt: clock(),
      dryRun: request.dryRun,
    );
    fetching.value = true;
    try {
      final outcome = await r.run(
        request,
        onEvent: _onEvent,
        cancellation: cancellation,
      );
      if (!request.dryRun && outcome.arrived.isNotEmpty) {
        markArrived(series.seriesId, episode);
      }
      lastRun.value = FetchReport(
        runs: [
          FetchRunResult(
            seriesId: series.seriesId,
            seriesTitle: seriesTitle,
            episode: episode,
            outcome: outcome,
          ),
        ],
        finishedAt: DateTime.now(),
      );
      return outcome;
    } finally {
      _cancellation = null;
      state.value = const FetchIdle();
      fetching.value = false;
    }
  }

  void _onEvent(FetchEvent event) {
    final s = state.value;
    if (s is! FetchRunning) return;
    switch (event) {
      case FetchStatusEvent(:final text):
        state.value = s.copyWith(status: text);
      case FetchProgressEvent(:final percent):
        state.value = s.copyWith(progress: percent);
      case FetchFileEvent() || FetchLogEvent():
        break;
    }
  }

  /// The Cancel button: TERM, then KILL after the runner's grace. The state
  /// says "cancelling" at once — the runner still has to see the script die,
  /// drain its output and list the destination, which can take a second or
  /// two — so every surface can show it and the button cannot be pressed
  /// twice.
  void cancel() {
    switch (state.value) {
      case final FetchRunning s when !s.cancelling:
        state.value = s.copyWith(cancelling: true);
      case final FetchSearching s when !s.cancelling:
        state.value = s.copyWith(cancelling: true);
      default:
        break;
    }
    _cancellation?.cancel();
  }

  /// The quit hook: stop the script now and return promptly.
  Future<void> terminate() async {
    _cancellation?.cancel();
    await runner?.terminate();
  }

  /// Cancel as a BUTTON offers it — the header's Cancel tab, the card's
  /// strip, the show page's button — or null when there is nothing to cancel
  /// or Cancel was already pressed (the button is then spent). A tear-off of
  /// this object, so a header spec carrying it compares equal from one build
  /// to the next.
  VoidCallback? get cancelPressed => switch (state.value) {
    FetchRunning(cancelling: false) ||
    FetchSearching(cancelling: false) => _cancelUnlessDoubleClick,
    _ => null,
  };

  void _cancelUnlessDoubleClick() {
    final startedAt = switch (state.value) {
      FetchRunning(:final startedAt) => startedAt,
      FetchSearching(:final startedAt) => startedAt,
      FetchIdle() => null,
    };
    if (startedAt == null) return;
    if (clock().difference(startedAt) < doubleClickGuard) return;
    cancel();
  }

  void markArrived(int seriesId, int episode) {
    final next = {
      for (final MapEntry(key: k, value: v) in arrivedUnscanned.value.entries)
        k: {...v},
    };
    (next[seriesId] ??= {}).add(episode);
    arrivedUnscanned.value = next;
  }

  /// A scan completed (not stopped): whatever arrived has been read.
  void markScanned() => arrivedUnscanned.value = const {};

  void dispose() {
    state.dispose();
    fetching.dispose();
    lastRun.dispose();
    arrivedUnscanned.dispose();
    searchReady.dispose();
  }
}
