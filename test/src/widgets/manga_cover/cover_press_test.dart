import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/motion/motion_tier.dart';
import 'package:kuchie/src/widgets/manga_cover/grid/manga_cover_grid_tile.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  var opened = 0;
  var held = 0;
  setUp(() => opened = held = 0);

  Widget tile({MotionTier tier = MotionTier.full}) => ProviderScope(
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MotionTierScope(
        tier: tier,
        child: Scaffold(
          body: ListView(
            children: [
              Align(
                child: SizedBox(
                  width: 200,
                  height: 300,
                  child: MangaCoverGridTile(
                    titleOverride: 'One',
                    coverImage: const AssetImage('missing.png'),
                    showBadges: false,
                    onPressed: () => opened++,
                    onLongPress: () => held++,
                  ),
                ),
              ),
              const SizedBox(height: 2000),
            ],
          ),
        ),
      ),
    ),
  );

  double scale(WidgetTester tester) => tester
      .widget<ScaleTransition>(
        find.descendant(
          of: find.byType(MangaCoverGridTile),
          matching: find.byType(ScaleTransition),
        ),
      )
      .scale
      .value;

  testWidgets('a cover gives way under the finger and comes back', (
    tester,
  ) async {
    await tester.pumpWidget(tile());
    expect(scale(tester), 1);
    final card = tester.element(find.byType(Card));
    final finger = await tester.startGesture(const Offset(400, 150));
    await tester.pump(kPressTimeout);
    await tester.pump(const Duration(milliseconds: 150));
    expect(scale(tester), closeTo(.96, .001));
    await finger.up();
    await tester.pumpAndSettle();
    expect(scale(tester), 1);
    expect(opened, 1);
    expect(tester.element(find.byType(Card)), same(card));
  });

  testWidgets('a quick tap still shows it', (tester) async {
    await tester.pumpWidget(tile());
    await tester.tap(find.byType(MangaCoverGridTile));
    expect(opened, 1);
    var smallest = 1.0;
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 10));
      if (scale(tester) < smallest) smallest = scale(tester);
    }
    expect(smallest, lessThan(.97));
    expect(scale(tester), 1);
  });

  testWidgets('scrolling on, and choosing it, let it go', (tester) async {
    await tester.pumpWidget(tile());
    final finger = await tester.startGesture(const Offset(400, 150));
    await tester.pump(kPressTimeout);
    await tester.pump(const Duration(milliseconds: 150));
    expect(scale(tester), lessThan(1));
    await finger.moveBy(const Offset(0, -60));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(scale(tester), 1);
    await finger.up();
    await tester.pumpAndSettle();
    expect(opened, 0);

    final hold = await tester.startGesture(
      tester.getCenter(find.byType(MangaCoverGridTile)),
    );
    await tester.pump(kPressTimeout);
    await tester.pump(const Duration(milliseconds: 150));
    expect(scale(tester), lessThan(1));
    await tester.pump(kLongPressTimeout);
    await tester.pump(const Duration(milliseconds: 300));
    expect(held, 1);
    expect(scale(tester), 1);
    await hold.up();
  });

  testWidgets('nothing moves with animations off', (tester) async {
    await tester.pumpWidget(tile(tier: MotionTier.off));
    final finger = await tester.startGesture(const Offset(400, 150));
    await tester.pump(kPressTimeout);
    await tester.pump(const Duration(milliseconds: 150));
    expect(scale(tester), 1);
    await finger.up();
    await tester.pumpAndSettle();
    expect(opened, 1);
  });

  testWidgets('a cover that goes while pressed leaves nothing running', (
    tester,
  ) async {
    await tester.pumpWidget(tile());
    await tester.tap(find.byType(MangaCoverGridTile));
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });
}
