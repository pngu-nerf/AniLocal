import 'package:anilocal/ui/series_detail/missing_episode_tiles.dart';
import 'package:anilocal/ui/theme/xp_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The ghost tile's menu: Hide always; Fetch only when a script is ready
/// (the callback is set) — an action fails ABSENT, never disabled-and-shown.
void main() {
  Future<void> pump(WidgetTester tester, {VoidCallback? onFetch}) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: XpTheme.data(),
        home: Scaffold(
          body: MissingSingleTile(number: 4, onHide: () {}, onFetch: onFetch),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Missing episode options'));
    await tester.pumpAndSettle();
  }

  testWidgets('no Fetch script ready: only Hide', (tester) async {
    await pump(tester);
    expect(find.text('Hide missing episode'), findsOneWidget);
    expect(find.text('Fetch this episode'), findsNothing);
  });

  testWidgets('Fetch ready: the item appears and fires', (tester) async {
    var fetched = 0;
    await pump(tester, onFetch: () => fetched++);
    expect(find.text('Fetch this episode'), findsOneWidget);
    await tester.tap(find.text('Fetch this episode'));
    await tester.pumpAndSettle();
    expect(fetched, 1);
  });
}
