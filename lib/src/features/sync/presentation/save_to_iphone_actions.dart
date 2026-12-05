import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../utils/device_name.dart';
import '../../../utils/misc/toast/toast.dart';
import '../../local_collection/presentation/local_ui.dart';
import '../../manga_book/data/manga_book/manga_book_repository.dart';
import '../../manga_book/domain/chapter/chapter_model.dart';
import '../controller/save_to_iphone.dart';
import '../data/sync_state_store.dart';

const saveToIphoneIcon = FluentIcons.phone_arrow_right_24_regular;
const onIphoneIcon = FluentIcons.phone_checkmark_20_regular;

String saveToIphoneLabel(BuildContext context) =>
    localText(context, 'Save to iPhone', 'Simpan di iPhone');

String removeFromIphoneLabel(BuildContext context) =>
    localText(context, 'Remove from iPhone', 'Hapus dari iPhone');

/// Where a download from the server's screens goes: the reader's choice in
/// Sync while saving here is possible, the server otherwise.
DownloadsTarget downloadsTargetOf(WidgetRef ref) =>
    ref.read(saveToIphoneAvailableProvider)
    ? ref.read(downloadsTargetProvider)
    : DownloadsTarget.server;

/// Downloads [chapterIds] where the reader chose: [onServer] queues them on
/// the server, and This iPhone or Both save them here as well.
Future<void> downloadWhereChosen(
  BuildContext context,
  WidgetRef ref,
  List<int> chapterIds, {
  required Future<void> Function() onServer,
}) async {
  final target = downloadsTargetOf(ref);
  if (target.onServer) await onServer();
  if (!target.onIphone || !context.mounted) return;
  await saveChapterIdsToIphone(context, ref, chapterIds);
}

/// [saveChaptersToIphone] for server chapter ids.
Future<void> saveChapterIdsToIphone(
  BuildContext context,
  WidgetRef ref,
  List<int> chapterIds,
) async {
  if (chapterIds.isEmpty) return;
  List<ChapterDto>? chapters;
  try {
    chapters = await ref
        .read(mangaBookRepositoryProvider)
        .getChaptersByIds(chapterIds);
  } catch (_) {
    chapters = null;
  }
  if (!context.mounted) return;
  if (chapters == null || chapters.isEmpty) {
    ref
        .read(toastProvider)
        ?.showError(
          localText(
            context,
            "Couldn't save to this iPhone. Try again.",
            'Gagal menyimpan di iPhone ini. Coba lagi.',
          ),
        );
    return;
  }
  await saveChaptersToIphone(context, ref, chapters);
}

/// Queues [chapters] for saving on this iPhone and says what happened.
Future<void> saveChaptersToIphone(
  BuildContext context,
  WidgetRef ref,
  List<ChapterDto> chapters,
) async {
  final toast = ref.read(toastProvider);
  final english = Localizations.localeOf(context).languageCode != 'id';
  final byManga = <int, List<ChapterDto>>{};
  for (final chapter in chapters) {
    byManga.putIfAbsent(chapter.mangaId, () => []).add(chapter);
  }
  var queued = 0;
  var unlinked = false;
  try {
    for (final MapEntry(key: mangaId, value: list) in byManga.entries) {
      final count = await ref.read(saveToIphoneProvider).save(mangaId, list);
      if (count == null) {
        unlinked = true;
      } else {
        queued += count;
      }
    }
  } catch (_) {
    toast?.showError(
      deviceText(
        english
            ? "Couldn't save to this iPhone. Try again."
            : 'Gagal menyimpan di iPhone ini. Coba lagi.',
      ),
    );
    return;
  }
  if (queued > 0) {
    toast?.show(
      deviceText(
        english
            ? 'Saving $queued ${queued == 1 ? 'chapter' : 'chapters'} to this iPhone'
            : 'Menyimpan $queued chapter di iPhone ini',
      ),
      instantShow: true,
    );
  } else if (unlinked) {
    // The series syncs once it is in the library and Library & history
    // is kept on this iPhone.
    toast?.showError(
      deviceText(
        english
            ? "This series isn't on this iPhone yet. Add it to your library and sync first."
            : 'Seri ini belum ada di iPhone ini. Tambahkan ke library lalu sinkronkan dulu.',
      ),
    );
  } else {
    toast?.show(
      deviceText(
        english ? 'Already on this iPhone' : 'Sudah ada di iPhone ini',
      ),
      instantShow: true,
    );
  }
}

/// Deletes this iPhone's copy of [chapters]; the server keeps its own.
Future<void> removeChaptersFromIphone(
  WidgetRef ref,
  List<ChapterDto> chapters,
) async {
  final byManga = <int, List<ChapterDto>>{};
  for (final chapter in chapters) {
    byManga.putIfAbsent(chapter.mangaId, () => []).add(chapter);
  }
  for (final MapEntry(key: mangaId, value: list) in byManga.entries) {
    await ref.read(saveToIphoneProvider).remove(mangaId, list);
  }
}

/// A chapter row's mark for its copy here: saved, saving or failed.
class IphoneCopyMark extends ConsumerWidget {
  const IphoneCopyMark({super.key, required this.chapter});

  final ChapterDto chapter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final copy = ref.watch(iphoneCopyProvider((chapter.mangaId, chapter.url)));
    final cs = Theme.of(context).colorScheme;
    final Widget mark = switch (copy.state) {
      IphoneCopy.none => const SizedBox.shrink(),
      IphoneCopy.saved => Icon(onIphoneIcon, size: 16, color: cs.primary),
      IphoneCopy.failed => Icon(saveToIphoneIcon, size: 16, color: cs.error),
      IphoneCopy.saving => SizedBox.square(
        dimension: 12,
        child: CircularProgressIndicator(strokeWidth: 2, value: copy.progress),
      ),
    };
    if (copy.state == IphoneCopy.none) return mark;
    return Semantics(
      label: switch (copy.state) {
        IphoneCopy.saved => localText(context, 'On iPhone', 'Di iPhone'),
        IphoneCopy.failed => localText(
          context,
          "Couldn't save to iPhone",
          'Gagal disimpan di iPhone',
        ),
        _ => localText(context, 'Saving to iPhone', 'Menyimpan di iPhone'),
      },
      child: Padding(padding: const EdgeInsets.only(right: 4), child: mark),
    );
  }
}
