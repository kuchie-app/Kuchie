import 'package:material_ui/material_ui.dart';

/// Floating Reader controls sit over manga pages regardless of the app theme.
abstract final class ReaderOverlayColors {
  static const seekBarSurface = Color(0x99000000);
  static const seekBarAccent = Color(0xFFAFC7FF);
  static const chapterPickerGlassTint = Color(0x30000000);
  static const chapterPickerSurface = Color(0xC4000000);
  static const selectedChapterFill = Color(0x23FFFFFF);
  static const chapterPickerButtonSurface = Colors.black54;

  /// Tints the glass over a page. Untinted glass turns light or dark with
  /// the artwork behind it, each button on its own, and shows through any
  /// tint that isn't opaque.
  static const glassShade = Color(0xFF4A4B50);
  static const pageCounterSurface = Color(0xB8000000);
  static const toolbarPreviewPage = Color(0xFFE3E4EA);
  static const toolbarPreviewBadge = Color(0xFF1B1C1E);
  static const scrollIndicator = Color(0xB3FFFFFF);
  static const scrollIndicatorEdge = Color(0x66000000);

  /// The back of a page being turned, from its free edge to the fold.
  static const pageCurlBack = <Color>[
    Color(0xFFD8D8D6),
    Color(0xFFF7F7F5),
    Color(0xFFB4B4B2),
  ];
  static const pageCurlShadow = <Color>[Color(0x66000000), Color(0x00000000)];
  static const topBarScrim = <Color>[
    Color(0x80000000),
    Color(0x50000000),
    Colors.transparent,
  ];
}

/// A Reader canvas can have a different brightness than the app theme.
Color readerCanvasForeground(Color canvas) =>
    ThemeData.estimateBrightnessForColor(canvas) == Brightness.dark
    ? Colors.white
    : Colors.black;
