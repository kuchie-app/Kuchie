import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../../routes/router_config.dart';
import '../../../manga_book/domain/manga/manga_model.dart';

/// Opens [manga] from the Library on the series page, in either mode: Local
/// mode answers it from this iPhone.
void openLibraryManga(
  BuildContext context,
  MangaDto manga, {
  int? categoryId,
}) => unawaited(
  MangaRoute(mangaId: manga.id, categoryId: categoryId).push(context),
);
