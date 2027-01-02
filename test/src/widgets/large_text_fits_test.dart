import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_segments.dart';
import 'package:kuchie/src/widgets/manga_cover/widgets/manga_badges.dart';
import 'package:kuchie/src/widgets/panel/panel_rows.dart';
import 'package:material_ui/material_ui.dart';

/// The largest text iOS offers makes 17 points 53.
const _largest = TextScaler.linear(3.12);

Widget _app(Widget child) => MaterialApp(
  home: Scaffold(
    body: MediaQuery(
      data: const MediaQueryData(size: Size(375, 667), textScaler: _largest),
      child: child,
    ),
  ),
);

void main() {
  /// The words of [text] are drawn whole: nothing above them is lower.
  void expectWhole(WidgetTester tester, String text) {
    final paragraph = tester.renderObject<RenderParagraph>(find.text(text));
    final words = paragraph.textSize.height;
    expect(paragraph.size.height, greaterThanOrEqualTo(words), reason: text);
    for (
      RenderObject? box = paragraph.parent;
      box is RenderBox && box is! RenderView;
      box = box.parent
    ) {
      if (box.size.height < words) {
        fail('$text is $words high in ${box.runtimeType} ${box.size}');
      }
    }
  }

  setUp(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.single;
    view.devicePixelRatio = 1;
    view.physicalSize = const Size(375, 667);
    addTearDown(view.reset);
  });

  testWidgets('the choices of a filter', (tester) async {
    await tester.pumpWidget(
      _app(
        PanelSegmentRow<int>(
          title: 'Downloaded',
          options: const [(0, 'Any'), (1, 'Yes'), (2, 'No')],
          value: 0,
          onChanged: (_) {},
        ),
      ),
    );
    for (final choice in ['Any', 'Yes', 'No']) {
      expectWhole(tester, choice);
    }
  });

  testWidgets('a count on a cover', (tester) async {
    await tester.pumpWidget(
      _app(
        const Align(
          child: MangaBadge(
            text: '123',
            color: Colors.blue,
            textColor: Colors.white,
          ),
        ),
      ),
    );
    expectWhole(tester, '123');
  });

  testWidgets('a row of tabs', (tester) async {
    await tester.pumpWidget(
      _app(
        Align(
          child: fittingTabs(
            const DefaultTabController(
              length: 2,
              child: TabBar(
                isScrollable: true,
                tabs: [
                  Tab(text: 'Sources'),
                  Tab(text: 'Extensions'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    expectWhole(tester, 'Sources');
    expectWhole(tester, 'Extensions');
  });
}
