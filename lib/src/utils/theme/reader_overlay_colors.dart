import 'package:material_ui/material_ui.dart';

/// Floating Reader controls sit over manga pages regardless of the app theme.
abstract final class ReaderOverlayColors {
  static const seekBarSurface = Color(0x99000000);
  static const seekBarAccent = Color(0xFFAFC7FF);

  /// Android draws no blur behind a panel: it covers the page itself.
  static const solidPanel = Color(0xF51E1E22);
  static const chapterPickerGlassTint = Color(0x30000000);
  static const chapterPickerSurface = Color(0xC4000000);
  static const selectedChapterFill = Color(0x23FFFFFF);
  static const chapterPickerButtonSurface = Colors.black54;

  /// Dims the clear glass over a page: a light grey on a white page, as iOS's
  /// own reader buttons look, with white icons still readable (3:1).
  static const glassShade = Color(0x73000000);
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
