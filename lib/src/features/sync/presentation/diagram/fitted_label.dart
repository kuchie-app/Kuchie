import 'package:flutter/painting.dart';

/// Smaller than this part of its own size, a count can't be read.
const _smallest = .7;

/// [text] laid out on one line at most [width] wide, for a small screen in a
/// drawing: smaller where it has to be. A count ("12345/67890") that would
/// get too small to read leaves out its total, which the bar under it shows,
/// and then its last digits ("12M"). The page's own text has it in full.
TextPainter fittedLabel(
  String text, {
  required TextStyle style,
  required double width,
  TextScaler textScaler = TextScaler.noScaling,
}) {
  TextPainter at(String shown, double scale) => TextPainter(
    text: TextSpan(
      text: shown,
      style: style.copyWith(fontSize: style.fontSize! * scale),
    ),
    textDirection: TextDirection.ltr,
    textScaler: textScaler,
    maxLines: 1,
  )..layout();
  final count = text.split('/').first;
  final forms = {text, count, shortCount(count)};
  for (final shown in forms) {
    final full = at(shown, 1);
    if (full.width <= width) return full;
    final scale = width / full.width;
    full.dispose();
    if (scale >= _smallest || shown == forms.last) return at(shown, scale);
  }
  throw StateError('unreachable');
}

/// "12345678" as "12M", rounded down: a copy never looks further than it is.
/// The signs are the same in every language. Other texts stay as they are.
String shortCount(String text) {
  final match = RegExp(r'^(\+?)(\d{5,})$').firstMatch(text);
  if (match == null) return text;
  final digits = match[2]!;
  final thousands = ((digits.length - 1) ~/ 3).clamp(1, 4);
  final shown = digits.substring(0, digits.length - 3 * thousands);
  return '${match[1]}$shown${'KMBT'[thousands - 1]}';
}
