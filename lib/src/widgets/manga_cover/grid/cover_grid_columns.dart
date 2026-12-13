// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:math';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../features/library/presentation/library/controller/library_controller.dart';

/// Columns that fit a screen [width] with cards about 190 wide.
int iosAutoColumns(double width) => max(2, (width / 190).floor());

/// The most Items per row the setting offers.
const kMaxCoverGridColumns = 10;

/// Items per row until the reader changes it: 2 upright and 5 sideways on a
/// phone; on a tablet or a window, as many 190-wide cards as fit.
int defaultCoverGridColumns(BuildContext context, {required bool landscape}) {
  final size = MediaQuery.sizeOf(context);
  if (size.shortestSide < 600) return landscape ? 5 : 2;
  return iosAutoColumns(landscape ? size.longestSide : size.shortestSide);
}

/// The Items per row setting for one orientation. A stored 0 (the old
/// "Auto") reads as the default.
int coverGridColumnsFor(
  BuildContext context,
  WidgetRef ref, {
  required bool landscape,
}) {
  final stored =
      (landscape
          ? ref.watch(libraryLandscapeColumnsProvider)
          : ref.watch(libraryPortraitColumnsProvider)) ??
      0;
  return stored > 0
      ? min(stored, kMaxCoverGridColumns)
      : defaultCoverGridColumns(context, landscape: landscape);
}

/// Columns of every cover grid (Library, a source's page, Updates): the
/// reader's Items per row for how the screen is held now.
int coverGridColumns(BuildContext context, WidgetRef ref) =>
    coverGridColumnsFor(
      context,
      ref,
      landscape: MediaQuery.orientationOf(context) == Orientation.landscape,
    );
