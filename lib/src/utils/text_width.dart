// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:material_ui/material_ui.dart';

/// The width of a whole line and of its longest word.
typedef MeasuredText = ({double line, double word});

final _measured = <Object, MeasuredText>{};
bool _listening = false;

/// How wide [text] is on one line, and its longest word, as a [Text] with
/// [style] would draw it here. Rows ask again at every rebuild, such as each
/// step of a slider, so what was measured is kept.
MeasuredText measureText(BuildContext context, String text, TextStyle? style) {
  if (!_listening) {
    _listening = true;
    PaintingBinding.instance.systemFonts.addListener(_measured.clear);
  }
  final bold = MediaQuery.boldTextOf(context);
  final scaler = MediaQuery.textScalerOf(context);
  final direction = Directionality.of(context);
  final key = (text, style, scaler, direction, bold);
  final known = _measured[key];
  if (known != null) return known;
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: bold
          ? (style ?? const TextStyle()).copyWith(fontWeight: FontWeight.bold)
          : style,
    ),
    textDirection: direction,
    textScaler: scaler,
  )..layout();
  final result = (line: painter.width, word: painter.minIntrinsicWidth);
  painter.dispose();
  if (_measured.length >= 400) _measured.clear();
  return _measured[key] = result;
}
