import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/widgets/ios/scroll_under_scaffold.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget page() => MaterialApp(
    home: ScrollUnderScaffold(
      appBar: AppBar(title: const Text('Title')),
      body: ListView(
        children: [
          for (var i = 0; i < 40; i++)
            SizedBox(height: 60, child: Text('Row $i')),
        ],
      ),
    ),
  );

  Finder fill() => find.descendant(
    of: find.byType(IgnorePointer),
    matching: find.byType(DecoratedBox),
  );

  testWidgets('the list starts below the bar and scrolls on under it', (
    tester,
  ) async {
    await tester.pumpWidget(page());
    final barBottom = tester.getBottomLeft(find.byType(AppBar)).dy;

    // At rest the first row is below the bar and nothing covers it.
    expect(tester.getTopLeft(find.text('Row 0')).dy, barBottom);
    expect(fill(), findsNothing);

    await tester.drag(find.text('Row 3'), const Offset(0, -150));
    await tester.pump();

    // A row has gone up behind the bar, which now sets itself apart.
    expect(tester.getTopLeft(find.text('Row 2')).dy, lessThan(barBottom));
    expect(fill(), findsOneWidget);
  });

  testWidgets('a list under controls that stay fades only once scrolled', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            const SizedBox(height: 80),
            Expanded(
              child: ListTopFade(
                child: ListView(children: const [SizedBox(height: 3000)]),
              ),
            ),
          ],
        ),
      ),
    );
    final shade = find.descendant(
      of: find.byType(ListTopFade),
      matching: find.byType(DecoratedBox),
    );
    expect(shade, findsNothing);
    await tester.drag(find.byType(ListView), const Offset(0, -100));
    await tester.pump();
    expect(tester.getTopLeft(shade).dy, 80);
    expect(tester.getSize(shade).height, ScrollUnderScaffold.edgeFade);
    await tester.drag(find.byType(ListView), const Offset(0, 100));
    await tester.pump();
    expect(shade, findsNothing);
  });
}
