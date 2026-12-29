import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/widgets/keeps_list_place.dart';
import 'package:material_ui/material_ui.dart';

/// On an Android foldable the series page was replaced by the crash page: what
/// is around the list was new and had no size yet when the list was measured.
void main() {
  testWidgets('keeps the place when what is around the list is new', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: _Page())));
    tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .jumpTo(3000);
    await tester.pump();
    final top = _top(tester);
    expect(top, greaterThan(20));

    for (final width in <double>[850, 400, 850, 400]) {
      tester.view.physicalSize = Size(width, 900);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(tester.takeException(), isNull);
      expect(_top(tester), closeTo(top, width == 400 ? 0 : 3));
    }
  });
}

int _top(WidgetTester tester) => [
  for (final tile in find.byType(_Tile).evaluate())
    if ((tile.renderObject! as RenderBox).localToGlobal(Offset.zero).dy >= -1)
      (tile.widget as _Tile).id,
].reduce((a, b) => a < b ? a : b);

class _Page extends StatefulWidget {
  const _Page();

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  final _key = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width > 600;
    final list = KeepsListPlace(
      key: _key,
      layout: wide,
      idOf: (widget) => widget is _Tile ? widget.id : null,
      ids: () => [for (var id = 0; id < 200; id++) id],
      child: GridView.count(
        crossAxisCount: wide ? 4 : 2,
        children: [for (var id = 0; id < 200; id++) _Tile(id)],
      ),
    );
    // A page transition is such a wrapper.
    return wide
        ? FractionalTranslation(translation: Offset.zero, child: list)
        : SizedBox(
            child: FractionalTranslation(translation: Offset.zero, child: list),
          );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.id);
  final int id;

  @override
  Widget build(BuildContext context) => Text('$id');
}
