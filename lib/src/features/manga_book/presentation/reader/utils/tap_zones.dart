import 'dart:ui';

import '../../../../../constants/enum.dart';

enum TapAction { previous, next, menu }

/// What a tap at [position] does. The reader and the pictures in its settings
/// both ask here, so the pictures cannot drift from the real zones.
TapAction tapActionForZone({
  required Offset position,
  required Size size,
  required ReaderNavigationLayout layout,
  required TapInvert tapInvert,
  required bool smallerTapZones,
}) {
  final leftAction = tapInvert.invertsHorizontal
      ? TapAction.next
      : TapAction.previous;
  final rightAction = tapInvert.invertsHorizontal
      ? TapAction.previous
      : TapAction.next;
  final topAction = tapInvert.invertsVertical
      ? TapAction.next
      : TapAction.previous;
  final bottomAction = tapInvert.invertsVertical
      ? TapAction.previous
      : TapAction.next;
  final edgeWidth = size.width * (smallerTapZones ? 0.25 : 1 / 3);
  final edgeHeight = size.height * (smallerTapZones ? 0.25 : 1 / 3);

  return switch (layout) {
    ReaderNavigationLayout.rightAndLeft =>
      position.dx < edgeWidth
          ? leftAction
          : position.dx >= size.width - edgeWidth
          ? rightAction
          : TapAction.menu,
    ReaderNavigationLayout.edge =>
      position.dx < edgeWidth || position.dx >= size.width - edgeWidth
          ? rightAction
          : position.dy >= size.height - edgeHeight
          ? leftAction
          : TapAction.menu,
    ReaderNavigationLayout.kindlish =>
      position.dy < edgeHeight
          ? TapAction.menu
          : position.dx < edgeWidth
          ? leftAction
          : rightAction,
    ReaderNavigationLayout.lShaped =>
      position.dy < edgeHeight
          ? topAction
          : position.dy >= size.height - edgeHeight
          ? bottomAction
          : position.dx < edgeWidth
          ? leftAction
          : position.dx >= size.width - edgeWidth
          ? rightAction
          : TapAction.menu,
    ReaderNavigationLayout.defaultNavigation ||
    ReaderNavigationLayout.disabled => TapAction.menu,
  };
}
