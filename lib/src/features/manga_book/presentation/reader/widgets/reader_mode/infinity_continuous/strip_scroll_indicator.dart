import 'package:material_ui/material_ui.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../../../../../../../utils/theme/reader_overlay_colors.dart';

/// How far through a chapter the top of the screen is, from 0 to 1.
///
/// Pages differ in height and most have not been laid out, so each page counts
/// the same and only the one on screen is measured.
double? stripProgress(
  Iterable<ItemPosition> positions, {
  required int firstPage,
  required int pageCount,
}) {
  if (pageCount < 1) return null;
  ItemPosition? top;
  ItemPosition? bottom;
  for (final position in positions) {
    if (position.itemTrailingEdge <= 0 || position.itemLeadingEdge >= 1) {
      continue;
    }
    if (top == null || position.index < top.index) top = position;
    if (bottom == null || position.index > bottom.index) bottom = position;
  }
  if (top == null || bottom == null) return null;
  double place(ItemPosition page, double at) {
    final height = page.itemTrailingEdge - page.itemLeadingEdge;
    final inside = height <= 0 ? 0.0 : (at - page.itemLeadingEdge) / height;
    return page.index - firstPage + inside.clamp(0.0, 1.0);
  }

  // Measured from the pages the screen starts and ends on, so the last page
  // reaches the end of the track.
  final start = place(top, 0);
  final end = place(bottom, 1);
  final hidden = pageCount - (end - start);
  if (hidden <= 0) return 0;
  return (start / hidden).clamp(0.0, 1.0);
}

/// A slim thumb along the edge of a strip, showing the place in the chapter.
class StripScrollIndicator extends StatelessWidget {
  const StripScrollIndicator({
    super.key,
    required this.positions,
    required this.axis,
    required this.reverse,
    required this.firstPage,
    required this.pageCount,
  });

  final ItemPositionsListener positions;
  final Axis axis;
  final bool reverse;

  /// Where the chapter on screen starts in the loaded strip.
  final int firstPage;
  final int pageCount;

  @override
  Widget build(BuildContext context) {
    final vertical = axis == Axis.vertical;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: SafeArea(
          child: Align(
            alignment: vertical
                ? Alignment.centerRight
                : Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: SizedBox(
                width: vertical ? 4 : null,
                height: vertical ? null : 4,
                child: ValueListenableBuilder(
                  valueListenable: positions.itemPositions,
                  child: SizedBox(
                    width: vertical ? 4 : 48,
                    height: vertical ? 48 : 4,
                    child: const DecoratedBox(
                      decoration: ShapeDecoration(
                        color: ReaderOverlayColors.scrollIndicator,
                        shape: StadiumBorder(
                          side: BorderSide(
                            color: ReaderOverlayColors.scrollIndicatorEdge,
                            width: .5,
                          ),
                        ),
                      ),
                    ),
                  ),
                  builder: (context, items, thumb) {
                    final progress = stripProgress(
                      items,
                      firstPage: firstPage,
                      pageCount: pageCount,
                    );
                    if (progress == null) return const SizedBox.shrink();
                    final at = (reverse ? 1 - progress : progress) * 2 - 1;
                    return Align(
                      alignment: vertical ? Alignment(0, at) : Alignment(at, 0),
                      child: thumb,
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
