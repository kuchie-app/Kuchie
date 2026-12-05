import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/reader_mode/infinity_continuous/strip_scroll_indicator.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

ItemPosition _page(int index, double from, double to) =>
    ItemPosition(index: index, itemLeadingEdge: from, itemTrailingEdge: to);

void main() {
  double? at(List<ItemPosition> pages, {int first = 0, int count = 4}) =>
      stripProgress(pages, firstPage: first, pageCount: count);

  test('runs from the first page to the end of the last', () {
    expect(at([_page(0, 0, 2)]), 0);
    expect(at([_page(3, -1, 1)]), 1);
    expect(at([_page(1, -1, 1), _page(2, 1, 3)]), closeTo(.43, .01));
  });

  test('counts from the chapter on screen, not the loaded strip', () {
    expect(at([_page(10, 0, 2)], first: 10), 0);
    expect(at([_page(13, -1, 1)], first: 10), 1);
  });

  test('has no place without pages, and no track for a short chapter', () {
    expect(at(const []), isNull);
    expect(at([_page(0, 0, 1)], count: 0), isNull);
    expect(at([_page(0, 0, .5)], count: 1), 0);
  });
}
