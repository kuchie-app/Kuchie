// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';

import '../utils/platform/platform_runtime.dart';
import 'db_keys.dart';

const kAppBarBottomHeight = 46.0;
const kDrawerWidth = 384.0;

Size kCalculateAppBarBottomSize(List<bool> checks) {
  final multiplier = checks
      .map((e) => e ? 1 : 0)
      .toList()
      .fold(0, (v1, v2) => v1 + v2);
  // Android's search field keeps a 48 px touch target, with 4 px around it.
  return Size.fromHeight(
    (isAndroidRuntime ? 56.0 : kAppBarBottomHeight) * multiplier,
  );
}

enum KEdgeInsets {
  a2(EdgeInsets.all(2)),
  a4(EdgeInsets.all(4)),
  a8(EdgeInsets.all(8)),
  a16(EdgeInsets.all(16)),
  h8v4(EdgeInsets.symmetric(horizontal: 8, vertical: 4)),
  h8v16(EdgeInsets.symmetric(horizontal: 8, vertical: 16)),
  h16v8(EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0)),
  h4v8(EdgeInsets.symmetric(horizontal: 4.0, vertical: 8.0)),
  h16v4(EdgeInsets.symmetric(horizontal: 16.0, vertical: 4.0)),
  h16(EdgeInsets.symmetric(horizontal: 16.0)),
  h8(EdgeInsets.symmetric(horizontal: 8.0)),
  v8(EdgeInsets.symmetric(vertical: 8)),
  v16(EdgeInsets.symmetric(vertical: 16)),
  v4(EdgeInsets.symmetric(vertical: 4)),
  h4(EdgeInsets.symmetric(horizontal: 4)),
  ol4(EdgeInsets.only(left: 4));

  const KEdgeInsets(this.size);

  final EdgeInsets size;
}

enum KBorderRadius {
  r8(BorderRadius.all(Radius.circular(8))),
  r12(BorderRadius.all(Radius.circular(12))),
  r16(BorderRadius.all(Radius.circular(16))),
  rT16(BorderRadius.vertical(top: Radius.circular(16))),
  r32(BorderRadius.all(Radius.circular(32)));

  const KBorderRadius(this.radius);
  final BorderRadius radius;
}

enum KRadius {
  r8(Radius.circular(8)),
  r12(Radius.circular(12)),
  r16(Radius.circular(16)),
  rT16(Radius.circular(16)),
  r32(Radius.circular(32));

  const KRadius(this.radius);
  final Radius radius;
}

const kMangaCoverAspectRatio = 2 / 3;

const kGridTitleExtent = 44.0;

/// Flutter's default Card margin removes 4 px from each edge.
const kMangaCoverCardInset = 8.0;

/// iPhone and iPad cover grids (Library, Browse): covers sit this far from
/// the screen edge, with no Card margin of their own.
const kCoverGridEdge = 10.0;

/// The gap between two covers of those grids, across and down.
const kCoverGridGap = 6.0;

/// Corner radius of a cover in those grids.
const kCoverGridRadius = 12.0;

/// Width over height of a cover in those grids: a little shorter than 2:3,
/// as iOS library apps show them.
const kCoverGridAspectRatio = .74;

const kDescriptiveCoverWidth = 120.0;

const kShortSearchCoverWidth = 144.0;

const kRecommendsTitleExtent = 36.0;

const kCompactCoverWidth = 60.0;

const kListTilePadding = 8.0;

/// Pass coverInset: 0 when drawing artwork directly rather than inside a Card.
double mangaCoverBoxHeight(
  double width, {
  double coverInset = kMangaCoverCardInset,
}) => max(0.0, width - coverInset) / kMangaCoverAspectRatio + coverInset;

/// Derive height from resolved cover width to preserve 2:3 at every column count.
SliverGridRegularTileLayout _coverTileLayout(
  SliverConstraints constraints, {
  required int crossAxisCount,
  required double crossAxisSpacing,
  required double mainAxisSpacing,
  required double titleExtent,
  required double coverInset,
  double aspectRatio = kMangaCoverAspectRatio,
}) {
  final usableCrossAxisExtent = max(
    0.0,
    constraints.crossAxisExtent - crossAxisSpacing * (crossAxisCount - 1),
  );
  final childCrossAxisExtent = usableCrossAxisExtent / crossAxisCount;
  final coverWidth = max(0.0, childCrossAxisExtent - coverInset);
  final childMainAxisExtent =
      coverWidth / aspectRatio + coverInset + titleExtent;
  return SliverGridRegularTileLayout(
    crossAxisCount: crossAxisCount,
    mainAxisStride: childMainAxisExtent + mainAxisSpacing,
    crossAxisStride: childCrossAxisExtent + crossAxisSpacing,
    childMainAxisExtent: childMainAxisExtent,
    childCrossAxisExtent: childCrossAxisExtent,
    reverseCrossAxis: axisDirectionIsReversed(constraints.crossAxisDirection),
  );
}

int _automaticCoverColumns(
  double width,
  double minCrossAxisExtent,
  double crossAxisSpacing,
) => max(
  1,
  ((width + crossAxisSpacing) / (minCrossAxisExtent + crossAxisSpacing))
      .floor(),
);

class MangaCoverSimpleGridDelegate extends SliverSimpleGridDelegate {
  const MangaCoverSimpleGridDelegate({required this.minCrossAxisExtent})
    : assert(minCrossAxisExtent > 0);

  final double minCrossAxisExtent;

  @override
  int getCrossAxisCount(
    SliverConstraints constraints,
    double crossAxisSpacing,
  ) => _automaticCoverColumns(
    constraints.crossAxisExtent,
    minCrossAxisExtent,
    crossAxisSpacing,
  );

  @override
  bool shouldRelayout(MangaCoverSimpleGridDelegate oldDelegate) =>
      oldDelegate.minCrossAxisExtent != minCrossAxisExtent;
}

class MangaCoverGridDelegate extends SliverGridDelegate {
  const MangaCoverGridDelegate({
    required this.minCrossAxisExtent,
    this.mainAxisSpacing = 0.0,
    this.crossAxisSpacing = 0.0,
    this.titleExtent = 0.0,
    this.coverInset = kMangaCoverCardInset,
    this.aspectRatio = kMangaCoverAspectRatio,
  }) : assert(minCrossAxisExtent > 0),
       maxCrossAxisExtent = null;

  const MangaCoverGridDelegate.maxExtent({
    required double maxCrossAxisExtent,
    this.mainAxisSpacing = 0.0,
    this.crossAxisSpacing = 0.0,
    this.titleExtent = 0.0,
    this.coverInset = kMangaCoverCardInset,
    this.aspectRatio = kMangaCoverAspectRatio,
  }) : assert(maxCrossAxisExtent > 0),
       maxCrossAxisExtent = maxCrossAxisExtent,
       minCrossAxisExtent = 0;

  final double minCrossAxisExtent;
  final double? maxCrossAxisExtent;
  final double mainAxisSpacing;
  final double crossAxisSpacing;
  final double titleExtent;

  /// Zero when drawing the cover directly, without Card margins.
  final double coverInset;

  /// Cover width over height.
  final double aspectRatio;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) => _coverTileLayout(
    constraints,
    crossAxisCount: maxCrossAxisExtent == null
        ? _automaticCoverColumns(
            constraints.crossAxisExtent,
            minCrossAxisExtent,
            crossAxisSpacing,
          )
        : max(
            1,
            (constraints.crossAxisExtent /
                    (maxCrossAxisExtent! + crossAxisSpacing))
                .ceil(),
          ),
    crossAxisSpacing: crossAxisSpacing,
    mainAxisSpacing: mainAxisSpacing,
    titleExtent: titleExtent,
    coverInset: coverInset,
    aspectRatio: aspectRatio,
  );

  @override
  bool shouldRelayout(MangaCoverGridDelegate oldDelegate) =>
      oldDelegate.minCrossAxisExtent != minCrossAxisExtent ||
      oldDelegate.maxCrossAxisExtent != maxCrossAxisExtent ||
      oldDelegate.mainAxisSpacing != mainAxisSpacing ||
      oldDelegate.crossAxisSpacing != crossAxisSpacing ||
      oldDelegate.titleExtent != titleExtent ||
      oldDelegate.coverInset != coverInset ||
      oldDelegate.aspectRatio != aspectRatio;
}

class MangaCoverFixedCountGridDelegate extends SliverGridDelegate {
  const MangaCoverFixedCountGridDelegate({
    required this.crossAxisCount,
    this.mainAxisSpacing = 0.0,
    this.crossAxisSpacing = 0.0,
    this.titleExtent = 0.0,
    this.coverInset = kMangaCoverCardInset,
    this.aspectRatio = kMangaCoverAspectRatio,
  }) : assert(crossAxisCount > 0);

  final int crossAxisCount;
  final double mainAxisSpacing;
  final double crossAxisSpacing;
  final double titleExtent;

  /// Zero when the tiles have no Card margin.
  final double coverInset;

  /// Cover width over height.
  final double aspectRatio;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) => _coverTileLayout(
    constraints,
    crossAxisCount: crossAxisCount,
    crossAxisSpacing: crossAxisSpacing,
    mainAxisSpacing: mainAxisSpacing,
    titleExtent: titleExtent,
    coverInset: coverInset,
    aspectRatio: aspectRatio,
  );

  @override
  bool shouldRelayout(MangaCoverFixedCountGridDelegate oldDelegate) =>
      oldDelegate.crossAxisCount != crossAxisCount ||
      oldDelegate.mainAxisSpacing != mainAxisSpacing ||
      oldDelegate.crossAxisSpacing != crossAxisSpacing ||
      oldDelegate.titleExtent != titleExtent ||
      oldDelegate.coverInset != coverInset ||
      oldDelegate.aspectRatio != aspectRatio;
}

/// Desktop scrollbar clearance: 10 px at maximum thumb width plus 4 px gap.
const kDesktopScrollbarGutter = 14.0;

const kDesktopPageInset = 16.0;

SliverGridDelegate mangaCoverGridDelegate(
  double? size, {
  bool titleBelow = false,
  double extraTitleExtent = 0.0,
}) => MangaCoverGridDelegate(
  minCrossAxisExtent: size ?? DBKeys.gridMangaCoverMinWidth.initial,
  crossAxisSpacing: 2.0,
  mainAxisSpacing: 2.0,
  titleExtent: (titleBelow ? kGridTitleExtent : 0.0) + extraTitleExtent,
);

SliverGridDelegate mangaCoverUniformGridDelegate(
  double? gridWidth,
  int fixedColumns, {
  bool titleBelow = false,
  double extraTitleExtent = 0.0,
}) => fixedColumns > 0
    ? MangaCoverFixedCountGridDelegate(
        crossAxisCount: fixedColumns,
        crossAxisSpacing: 2.0,
        mainAxisSpacing: 2.0,
        titleExtent: (titleBelow ? kGridTitleExtent : 0.0) + extraTitleExtent,
      )
    : mangaCoverGridDelegate(
        gridWidth,
        titleBelow: titleBelow,
        extraTitleExtent: extraTitleExtent,
      );

/// Clears the source list's filter bar (48) that stays pinned under the
/// title bar, so the fast scroll handle never covers it.
const kSourceFastScrollTopInset = 52.0;
