import 'package:anilocal/domain/models/fetch_state.dart';
import 'package:anilocal/ui/settings/settings_actions.dart';
import 'package:anilocal/ui/shell/header_spec.dart';
import 'package:anilocal/ui/theme/xp_theme.dart';
import 'package:anilocal/ui/widgets/header_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The header while a Fetch runs: the shared spinner, Scan disabled with the
/// FETCH wait sentence (not the scan's, not "add a folder first"), and the
/// readout's title. Scanning and fetching are separate states that share
/// only what is the same.
void main() {
  Future<void> pump(WidgetTester tester, HeaderActionsBar bar) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: XpTheme.data(),
        home: Scaffold(body: SizedBox(width: 900, height: 60, child: bar)),
      ),
    );
    await tester.pump();
  }

  testWidgets('fetching: spinner on, Scan disabled with the fetch sentence', (
    tester,
  ) async {
    var scanned = 0;
    await pump(
      tester,
      HeaderActionsBar(
        scanning: false,
        fetching: true,
        unmatchedCount: 0,
        onUnmatched: () {},
        onScan: () async => scanned++,
        onSettings: () {},
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byTooltip(kWaitForFetchTooltip), findsOneWidget);
    expect(find.byTooltip('Scan library folders'), findsNothing);
    await tester.tap(find.byTooltip(kWaitForFetchTooltip));
    await tester.pump();
    expect(scanned, 0);
  });

  testWidgets('idle: no spinner, Scan live', (tester) async {
    await pump(
      tester,
      HeaderActionsBar(
        scanning: false,
        unmatchedCount: 0,
        onUnmatched: () {},
        onScan: () async {},
        onSettings: () {},
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byTooltip('Scan library folders'), findsOneWidget);
  });

  test('AppActions.fetching participates in equality, so a fetch-only change '
      'republishes the header', () {
    Future<void> scan() async {}
    void noop() {}
    final a = AppActions(
      scanning: false,
      unmatchedCount: 0,
      onScan: scan,
      onUnmatched: noop,
      onSettings: noop,
    );
    final b = AppActions(
      scanning: false,
      unmatchedCount: 0,
      onScan: scan,
      onUnmatched: noop,
      onSettings: noop,
      fetching: true,
    );
    expect(a == b, isFalse);
    expect(a.fetching, isFalse, reason: 'defaults to false');
  });

  test('fetchingTitle', () {
    final at = DateTime(2026);
    expect(fetchingTitle(const FetchIdle()), 'Fetching…');
    expect(
      fetchingTitle(FetchRunning(seriesId: 1, episode: 4, startedAt: at)),
      'Fetching Ep 4…',
    );
    expect(
      fetchingTitle(
        FetchRunning(seriesId: 1, episode: 4, startedAt: at, progress: 40),
      ),
      'Fetching Ep 4 · 40%',
    );
    expect(
      fetchingTitle(
        FetchRunning(
          seriesId: 1,
          episode: 4,
          startedAt: at,
          status: 'Copying',
          progress: 40,
        ),
      ),
      'Fetching Ep 4 · 40%',
      reason: 'the percentage beats the status word: one short line',
    );
    expect(
      fetchingTitle(
        FetchRunning(seriesId: 1, episode: 4, startedAt: at, status: 'Copying'),
      ),
      'Fetching Ep 4 · Copying',
      reason: 'the status word, until the script reports a percentage',
    );
    expect(
      fetchingTitle(
        FetchRunning(seriesId: 1, episode: 1, startedAt: at, dryRun: true),
      ),
      'Test run…',
    );
    expect(
      fetchingTitle(
        FetchRunning(
          seriesId: 1,
          episode: 4,
          startedAt: at,
          status: 'Copying',
          cancelling: true,
        ),
      ),
      'Cancelling Ep 4…',
      reason: 'cancelling beats whatever the script last said',
    );
    expect(
      fetchingTitle(
        FetchRunning(
          seriesId: 1,
          episode: 1,
          startedAt: at,
          dryRun: true,
          cancelling: true,
        ),
      ),
      'Cancelling test run…',
    );
  });
}
