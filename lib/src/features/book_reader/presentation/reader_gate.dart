// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:collection/collection.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../local_collection/data/local_library_bridge.dart';
import '../../manga_book/domain/chapter/chapter_model.dart';
import '../../manga_book/presentation/reader/controller/reader_controller.dart';
import '../../manga_book/presentation/reader/reader_screen.dart';
import 'book_reader_screen.dart';

/// Opens a chapter in the reader it needs: text for books, pages for
/// everything else.
class ReaderGate extends ConsumerWidget {
  const ReaderGate({super.key, required this.pages});

  final ReaderScreen pages;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ReaderScreen(:mangaId, :chapterId) = pages;
    // Books are only on this device, so a server's chapter needs no look.
    final here =
        !canBeServerId(chapterId) || ref.watch(localLibraryActiveProvider);
    if (!here) return pages;
    // Mostly known already, so the right reader is there from the start.
    final known = ref.read(localLibraryIndexProvider).value?.series[mangaId];
    final chapter = known?.chapters.firstWhereOrNull(
      (chapter) => localChapterNumber(known.id, chapter.id) == chapterId,
    );
    final isBook =
        chapter?.isBook ??
        ref.watch(
          chapterProvider(
            chapterId: chapterId,
          ).select((chapter) => chapter.value?.isBook),
        ) ??
        false;
    if (!isBook) return pages;
    return BookReaderScreen(mangaId: mangaId, chapterId: chapterId);
  }
}
