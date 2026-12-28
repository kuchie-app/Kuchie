import 'dart:async';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../routes/router_config.dart';
import '../../../manga_book/domain/manga/manga_model.dart';
import '../../../sync/controller/series_sides.dart';
import 'controller/library_manga_list.dart';

/// Opens [manga] from the Library on the series page, in either mode: Local
/// mode answers it from this iPhone.
void openLibraryManga(BuildContext context, MangaDto manga, {int? categoryId}) {
  void open(int id) =>
      unawaited(MangaRoute(mangaId: id, categoryId: categoryId).push(context));
  final container = ProviderScope.containerOf(context, listen: false);
  if (!container.read(libraryListsOtherSideProvider)) return open(manga.id);
  // The Library is about to change to the side that opens it.
  unawaited(
    container.read(seriesSidesProvider).current(manga.id).then((id) {
      if (context.mounted) open(id);
    }),
  );
}
