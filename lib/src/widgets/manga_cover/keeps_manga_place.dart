// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:material_ui/material_ui.dart';

import '../../features/manga_book/domain/manga/manga_model.dart';
import '../keeps_list_place.dart';
import 'grid/manga_cover_grid_tile.dart';
import 'list/manga_cover_descriptive_list_tile.dart';
import 'list/manga_cover_list_tile.dart';

/// [KeepsListPlace] for a list of covers: turned or unfolded it has more
/// columns, and the same number of pixels down is another series.
class KeepsMangaPlace extends StatelessWidget {
  const KeepsMangaPlace({
    super.key,
    required this.items,
    this.inset = 0,
    required this.child,
  });

  /// The series in list order.
  final Iterable<MangaDto> Function() items;

  /// Height of what floats over the top of the list.
  final double inset;

  final Widget child;

  /// The series a cover tile shows.
  static int? idOf(Widget widget) => switch (widget) {
    MangaCoverGridTile(:final manga) => manga?.id,
    MangaCoverListTile(:final manga) => manga?.id,
    MangaCoverDescriptiveListTile(:final manga) => manga?.id,
    _ => null,
  };

  @override
  Widget build(BuildContext context) => KeepsListPlace(
    layout: MediaQuery.sizeOf(context).width,
    idOf: idOf,
    ids: () => [for (final manga in items()) manga.id],
    inset: inset,
    child: child,
  );
}
