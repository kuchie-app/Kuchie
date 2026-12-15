import '../../../../../utils/webui_meta/webui_meta_codec.dart';
import '../../../data/manga_book/manga_book_repository.dart';

/// Saves notes through the repository of the current mode, so they land in
/// the local catalog or on the server alike.
Future<bool> persistMangaNotes({
  required MangaBookRepository repository,
  required int mangaId,
  required String rawText,
  required void Function() onSaved,
}) async {
  final trimmed = rawText.trimRight();
  try {
    if (trimmed.isEmpty) {
      await repository.deleteMangaMeta(
        mangaId: mangaId,
        key: webUiKey('notes'),
      );
    } else {
      await repository.patchMangaMeta(
        mangaId: mangaId,
        key: webUiKey('notes'),
        value: trimmed,
      );
    }
  } catch (_) {
    return false;
  }
  onSaved();
  return true;
}
