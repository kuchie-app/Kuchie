import 'package:flutter/painting.dart';

/// [text] laid out on one line at most [width] wide, for a small screen in a
/// drawing: smaller where it has to be. A count ("12345/67890") that would
/// get too small to read leaves out its total; the bar under it shows that.
TextPainter fittedLabel(
  String text, {
  required TextStyle style,
  required double width,
  TextScaler textScaler = TextScaler.noScaling,
}) {
  TextPainter at(double scale) => TextPainter(
    text: TextSpan(
      text: text,
      style: style.copyWith(fontSize: style.fontSize! * scale),
    ),
    textDirection: TextDirection.ltr,
    textScaler: textScaler,
    maxLines: 1,
  )..layout();
  final full = at(1);
  if (full.width <= width) return full;
  final scale = width / full.width;
  full.dispose();
  final slash = text.indexOf('/');
  if (slash > 0 && scale < .7) {
    return fittedLabel(
      text.substring(0, slash),
      style: style,
      width: width,
      textScaler: textScaler,
    );
  }
  return at(scale);
}
