// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:material_ui/material_ui.dart';

/// How far from a mark on a page slider a tap still means it.
const kBookmarkTapReach = 16.0;

/// The bookmarked page a tap at [position] along a slider means: the nearest
/// of [pages] in reach. Null where the tap means the place itself, as around
/// the page already on screen.
int? bookmarkAt(
  double position, {
  required List<int> pages,
  required int current,
  required double Function(int page) positionOf,
}) {
  int? nearest;
  var distance = kBookmarkTapReach;
  for (final page in pages) {
    final away = (positionOf(page) - position).abs();
    if (away <= distance) (nearest, distance) = (page, away);
  }
  return nearest == current ? null : nearest;
}

/// Draws a mark for each of [pages] on a slider, upright, 14 by 20; of marks
/// that would lie on one another only the first. The page on screen has its
/// mark in the slider's colour, so it is seen on the thumb.
void paintBookmarkMarks(
  Canvas canvas, {
  required List<int> pages,
  required int current,
  required Offset Function(int page) centerOf,
  required Color accent,
}) {
  Offset? last;
  for (final page in pages) {
    if (page == current) continue;
    final center = centerOf(page);
    if (last != null && (center - last).distance < 3) continue;
    last = center;
    _paintMark(canvas, center, fill: Colors.white, edge: _dark);
  }
  if (pages.contains(current)) {
    _paintMark(canvas, centerOf(current), fill: accent, edge: Colors.white);
  }
}

const _dark = Color(0xFF1B1B1E);

final _mark = () {
  const radius = Radius.circular(1.7);
  return Path()
    ..moveTo(2, 3.2)
    ..arcToPoint(const Offset(3.7, 1.5), radius: radius)
    ..lineTo(8.3, 1.5)
    ..arcToPoint(const Offset(10, 3.2), radius: radius)
    ..lineTo(10, 15)
    ..lineTo(6, 11.8)
    ..lineTo(2, 15)
    ..close();
}();

void _paintMark(
  Canvas canvas,
  Offset center, {
  required Color fill,
  required Color edge,
}) {
  canvas
    ..save()
    ..translate(center.dx - 7, center.dy - 10)
    ..scale(14 / 12)
    ..drawPath(_mark, Paint()..color = fill)
    ..drawPath(
      _mark,
      Paint()
        ..color = edge
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeJoin = StrokeJoin.round,
    )
    ..restore();
}
