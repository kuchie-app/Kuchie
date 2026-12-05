import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../browse_center/data/source_repository/source_repository.dart';
import '../../data/recommendations/similar_in_source.dart';
import '../../domain/manga/manga_model.dart';
import '../manga_details/controller/manga_details_controller.dart';

part 'similar_manga_controller.g.dart';

Duration? _noRetry(int retryCount, Object error) => null;

/// What to read after [mangaId] in the source it is read from.
@Riverpod(retry: _noRetry)
Future<SourceSuggestions> similarManga(Ref ref, int mangaId) async {
  final repository = ref.watch(sourceRepositoryProvider);
  final manga = mangaWithIdProvider(mangaId: mangaId);
  // Only what the search uses: reading progress also updates the series, and
  // must not ask the source again.
  final searchable = await ref.watch(
    manga.selectAsync(
      (manga) => manga == null
          ? null
          : (manga.title, manga.sourceId, manga.genre.join('\n')),
    ),
  );
  if (searchable == null) return (related: false, mangas: const <MangaDto>[]);
  final found = await similarInSource(
    repository,
    (await ref.read(manga.future))!,
  );
  // Scrolling away and back shows the same list without a new search.
  if (ref.mounted && found.mangas.isNotEmpty) ref.keepAlive();
  return (related: found.related, mangas: found.mangas.take(12).toList());
}
