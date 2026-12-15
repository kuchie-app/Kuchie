import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../../local_collection/data/local_library_bridge.dart';
import '../../../../local_collection/data/local_manga_book_repository.dart';
import '../../../data/manga_book/manga_book_repository.dart';
import 'manga_details_controller.dart';

/// Series an extension here is being asked the details of; false once it
/// answered or gave up, so a page doesn't go back to placeholders.
class LocalDetailsLoading extends Notifier<Map<int, bool>> {
  @override
  Map<int, bool> build() => const {};

  void start(int mangaId) {
    if (!state.containsKey(mangaId)) state = {...state, mangaId: true};
  }

  void finish(int mangaId) {
    if (state[mangaId] != false) state = {...state, mangaId: false};
  }
}

final localDetailsLoadingProvider =
    NotifierProvider<LocalDetailsLoading, Map<int, bool>>(
      LocalDetailsLoading.new,
    );

/// Whether the description and tags of series [mangaId] are on their way, so
/// its page shows where they will land.
final seriesDetailsLoadingProvider = Provider.autoDispose.family<bool, int>((
  ref,
  mangaId,
) {
  if (ref.watch(localLibraryActiveProvider)) {
    final asking = ref.watch(
      localDetailsLoadingProvider.select((all) => all[mangaId]),
    );
    // Null while the page still shows the Library's copy, without them.
    return (asking ??
            switch (ref.watch(mangaBookRepositoryProvider)) {
              final LocalMangaBookRepository local => local.wantsDetails(
                mangaId,
              ),
              _ => false,
            }) &&
        // Nothing here can ask for them; the chapter list says so.
        ref.watch(missingExtensionProvider(mangaId)).value == null;
  }
  // A server fetches a new series' details along with its chapters.
  final manga = ref.watch(mangaWithIdProvider(mangaId: mangaId));
  if (manga.value?.initialized ?? true) return false;
  return manga.isLoading ||
      ref.watch(mangaChapterListProvider(mangaId: mangaId)).isLoading ||
      ref.watch(mangaChapterCheckProvider(mangaId: mangaId))?.state ==
          ChapterCheckState.checking;
});
