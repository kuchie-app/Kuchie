import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/in_view_center.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<ScrollController> pump(
    WidgetTester tester, {
    double before = 0,
    VoidCallback? onTap,
  }) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ListView(
          controller: controller,
          children: [
            SizedBox(height: before),
            // A webtoon page many screens tall.
            SizedBox(
              height: 9000,
              child: InViewCenter(
                child: TextButton(onPressed: onTap, child: const Text('sign')),
              ),
            ),
          ],
        ),
      ),
    );
    return controller;
  }

  testWidgets('the sign of a tall page stays in the middle of the screen', (
    tester,
  ) async {
    var taps = 0;
    final controller = await pump(tester, onTap: () => taps++);
    expect(tester.getCenter(find.text('sign')).dy, closeTo(300, 1));

    controller.jumpTo(4000);
    await tester.pump();
    expect(tester.getCenter(find.text('sign')).dy, closeTo(300, 1));
    await tester.tap(find.text('sign'));
    expect(taps, 1, reason: 'Retry can be tapped where it is drawn');
  });

  testWidgets('it stays inside its own page', (tester) async {
    final controller = await pump(tester, before: 500);
    // The last 100 of the screen belong to the page: the sign is there.
    final sign = tester.getRect(find.byType(TextButton));
    expect(sign.top, greaterThanOrEqualTo(500));
    expect(sign.bottom, lessThanOrEqualTo(600));

    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pump();
    expect(tester.getCenter(find.text('sign')).dy, closeTo(300, 1));
  });
}
