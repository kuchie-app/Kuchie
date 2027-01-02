import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/widgets/shrink_to_fit.dart';

/// "Perpustakaan" beside the sync cloud was cut to "Perpustaka…". The test
/// font is a square per letter: ten letters of 20 are 200 wide.
void main() {
  Future<void> pump(WidgetTester tester, String text, double width) =>
      tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox(
              width: width,
              child: ShrinkToFit(
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 20),
                ),
              ),
            ),
          ),
        ),
      );

  Size drawn(WidgetTester tester) => tester.getRect(find.byType(Text)).size;

  testWidgets('text with room keeps its size', (tester) async {
    await pump(tester, 'ABCDEFGHIJ', 300);
    expect(drawn(tester), const Size(200, 20));
  });

  testWidgets('a little too long: smaller, and all of it', (tester) async {
    await pump(tester, 'ABCDEFGHIJ', 160);
    expect(drawn(tester), const Size(160, 16));
    expect(tester.getSize(find.byType(Text)), const Size(200, 20));
  });

  testWidgets('far too long: a quarter smaller, then cut', (tester) async {
    await pump(tester, 'ABCDEFGHIJKLMNOPQRST', 150);
    expect(drawn(tester).height, 15);
    expect(tester.getSize(find.byType(Text)).width, lessThanOrEqualTo(200));
  });
}
