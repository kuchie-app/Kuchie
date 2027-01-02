// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/misc/toast/toast.dart';
import '../../../../../utils/motion/after_transition.dart';
import '../../../../history/presentation/history_controller.dart';
import '../../../../local_collection/data/local_library_bridge.dart';
import '../../../../local_collection/data/local_manga_book_repository.dart';
import '../../../../offline/data/offline_download_providers.dart';
import '../../../../offline/data/offline_repository.dart';
import '../../../../settings/presentation/incognito/incognito_mode.dart';
import '../../../../sync/controller/server_mode.dart';
import '../../../../tracking/domain/track_progress_gate.dart';
import '../../../data/manga_book/manga_book_repository.dart';
import '../../../domain/chapter/chapter_bookmarks.dart';
import '../../../domain/chapter/chapter_model.dart';
import '../../../domain/chapter_page/chapter_page_model.dart';
import '../../manga_details/controller/manga_details_controller.dart';
import '../../manga_details/controller/scanlator_dedup.dart';
import '../../manga_details/controller/shown_marks.dart';
import '../controller/reader_controller.dart';
import '../controller/recent_chapter_pages.dart';
import 'download_ahead.dart';
import 'flush_progress_on_lifecycle.dart';
import 'reader_progress_queue.dart';
import 'reader_session.dart';

/// A chapter in the reader's window, with its pages.
typedef LoadedReaderChapter = ({
  ChapterPagesDto pages,
  ChapterDto chapter,
  int chapterId,
});

typedef _Unsaved = ({int chapterId, int page, int generation});

/// Every write of one reading, whichever mode started it.
class _Saves {
  Future<void> done = Future.value();

  void add(Future<void> save) => done = Future.wait([done, save]);
}

/// Saves the page being read, the same way in every reading mode: two seconds
/// after the last move, at once on a chapter's last page, and on leaving.
class ReaderProgress {
  ReaderProgress._(
    this._ref,
    this._scanlatorGroup,
    this._loaded,
    this._opened,
    this._recent, {
    ReaderProgress? before,
  }) : _restoring = _opened.$2 != 0,
       _at = _opened,
       _container = ProviderScope.containerOf(_ref.context, listen: false),
       _saves = before?._saves ?? _Saves() {
    if (before == null) return;
    _pages.addAll(before._pages);
    _readBefore.addAll({...before._readBefore, ...before._finished});
  }

  static const _settle = Duration(seconds: 2);

  final WidgetRef _ref;

  /// Can still be read while the reader is torn down, unlike [_ref].
  final ProviderContainer _container;
  final String _scanlatorGroup;
  final ObjectRef<List<LoadedReaderChapter>> _loaded;

  /// The chapter and page the reader opened at: where progress already
  /// stands, so opening and closing writes nothing.
  final (int, int) _opened;
  final RecentChapterPages _recent;

  /// The chapter and page on screen.
  (int, int) _at;
  bool _moved = false;

  /// The first visit after page 0 only restores the saved page.
  bool _restoring;

  /// The last page visited in each chapter.
  final _pages = <int, int>{};

  /// Chapters whose finish was already reported to trackers and downloads.
  final _finished = <int>{};

  /// The same for the reading modes before this one.
  final _readBefore = <int>{};

  bool _closed = false;
  _Unsaved? _unsaved;
  Timer? _debounce;
  final _Saves _saves;

  ReaderProgressQueue _queue(int id) => _ref
      .read(readerProgressQueuesProvider)
      .putIfAbsent(id, ReaderProgressQueue.new);

  int _lastPage(int chapterId) {
    for (final entry in _loaded.value) {
      if (entry.chapterId == chapterId) return entry.pages.pages.length - 1;
    }
    return -1;
  }

  /// The series [chapterId] belongs to: a combined one reads on from one
  /// source into another.
  int _mangaId(int chapterId) =>
      (_loaded.value.firstWhereOrNull((e) => e.chapterId == chapterId) ??
              _loaded.value.first)
          .chapter
          .mangaId;

  bool _isRead(int chapterId) =>
      _readBefore.contains(chapterId) ||
      _loaded.value.any(
        (entry) => entry.chapterId == chapterId && entry.chapter.user.isRead,
      );

  /// Where another reading mode goes on: the chapter on screen, as it would
  /// be left now, and its page.
  ({LoadedReaderChapter chapter, int page})? get place {
    final (chapterId, page) = _at;
    final loaded = _loaded.value.firstWhereOrNull(
      (entry) => entry.chapterId == chapterId,
    );
    if (loaded == null) return null;
    return (
      chapter: (
        pages: loaded.pages,
        chapter: _recent.left(chapterId) ?? loaded.chapter,
        chapterId: chapterId,
      ),
      page: page,
    );
  }

  /// The reader shows [page] of [chapterId].
  void visit(int chapterId, int page) {
    if (_closed) return;
    _at = (chapterId, page);
    if (_restoring) {
      _restoring = false;
      return;
    }
    unawaited(
      downloadAhead(
        _ref,
        _mangaId(chapterId),
        chapterId,
        page,
        readerScanlatorGroup: _scanlatorGroup,
      ).catchError((Object error) {
        debugPrint('$error');
      }),
    );
    if ((chapterId, page) != _opened) _moved = true;
    final last = _lastPage(chapterId);
    final atEnd = last >= 0 && page >= last;
    if (!_moved) {
      // Opened and closed again leaves a chapter unread. One with a single
      // page can't be moved in, so staying on it finishes it.
      if (atEnd && !_isRead(chapterId)) {
        _debounce?.cancel();
        _debounce = Timer(_settle, () => finish(chapterId));
      }
      return;
    }
    if (_ref.read(incognitoModeProvider)) return;
    // Scrolled back into another chapter: the page of the one left still counts.
    if (_unsaved != null && _unsaved!.chapterId != chapterId) _saveNow();
    final queue = _queue(chapterId);
    if (queue.syncing) return;
    _pages[chapterId] = page;
    _unsaved = (chapterId: chapterId, page: page, generation: queue.generation);
    _debounce?.cancel();
    if (atEnd) {
      _saveNow();
    } else {
      _debounce = Timer(_settle, _saveNow);
    }
  }

  /// Reading went on from [chapterId] into the next chapter.
  void finish(int chapterId) {
    if (_closed || _ref.read(incognitoModeProvider)) return;
    final queue = _queue(chapterId);
    if (queue.syncing) return;
    final last = _lastPage(chapterId);
    if (last < 0) return;
    final done = _isRead(chapterId) || _finished.contains(chapterId);
    // A read chapter only needs its page moved to the end of the re-read.
    if (done && (_pages[chapterId] ?? last) >= last) return;
    _pages[chapterId] = last;
    _unsaved = (chapterId: chapterId, page: last, generation: queue.generation);
    _saveNow();
  }

  /// Saves what isn't saved yet; done once every write is.
  Future<void> flush() {
    _saveNow();
    return _saves.done;
  }

  /// Saves the page for good: a fling still running while the reader slides
  /// away reads nothing more.
  Future<void> close() {
    _closed = true;
    final saving = flush();
    _showPlaces(saving);
    return saving;
  }

  /// Once the reader has slid away the series page and Updates show where
  /// each chapter was left, while [saving] may still wait for the server.
  void _showPlaces(Future<void> saving) {
    if (!_ref.context.mounted) return;
    final marks = <int, ChapterMarks>{};
    final series = <int>{};
    for (final id in _pages.keys) {
      final chapter = _recent.left(id);
      if (chapter == null) continue;
      series.add(chapter.mangaId);
      marks[id] = (
        isRead: chapter.user.isRead ? true : null,
        lastPageRead: chapter.user.lastPageRead,
        bookmarks: null,
      );
    }
    if (marks.isEmpty) return;
    final shown = _ref.read(shownMarksProvider.notifier);
    runAfterAnimations(() {
      final change = shown.show(series, marks);
      saving.whenComplete(() => shown.saved(change)).ignore();
    });
  }

  Set<int>? _bookmarksNow(int chapterId) {
    final open = chapterProvider(chapterId: chapterId);
    return _container.read(open.exists)
        ? _container.read(open).value?.bookmarks
        : null;
  }

  /// Keeps the chapter as it is left, so opened again it shows its page
  /// without waiting for the server.
  void _leave(_Unsaved unsaved) {
    final (:chapterId, :page, generation: _) = unsaved;
    final chapter = _loaded.value
        .firstWhereOrNull((entry) => entry.chapterId == chapterId)
        ?.chapter;
    final last = _lastPage(chapterId);
    if (chapter == null || last < 0) return;
    _recent
      ..unsent.add(chapterId)
      ..leave(
        withMarks(chapter, (
          isRead:
              page >= last ||
                  _finished.contains(chapterId) ||
                  _readBefore.contains(chapterId)
              ? true
              : null,
          lastPageRead: page,
          // Bookmarked while it was read, unlike the chapter as it opened.
          bookmarks: _bookmarksNow(chapterId),
        )),
      );
  }

  void _saveNow() {
    _debounce?.cancel();
    final unsaved = _unsaved;
    _unsaved = null;
    if (unsaved == null || !_ref.context.mounted) return;
    if (!_ref.read(incognitoModeProvider)) _leave(unsaved);
    _saves.add(_save(unsaved));
  }

  Future<void> _save(_Unsaved unsaved) async {
    final (:chapterId, :page, :generation) = unsaved;
    final queue = _queue(chapterId);
    if (queue.syncing || queue.generation != generation) {
      // Another device's place has taken this one's.
      _recent.forget(chapterId);
      return;
    }
    if (_ref.read(incognitoModeProvider)) return;
    final last = _lastPage(chapterId);
    if (last < 0) return;
    final mangaId = _mangaId(chapterId);
    final completed = page >= last;
    final firstFinish = completed && _finished.add(chapterId);
    final result = await recordReadingProgress(
      _ref,
      mangaId: mangaId,
      chapterId: chapterId,
      lastPageRead: page,
      isRead: completed,
      generation: generation,
    );
    if (queue.generation != generation) _recent.forget(chapterId);
    if (!result.hasError) _recent.unsent.remove(chapterId);
    final context = _ref.context;
    if (!context.mounted || queue.generation != generation) return;
    // Surface failed pushes for online-only users because they have no dirty row to retry.
    if (result.hasError) {
      _ref.read(toastProvider)?.showError(context.l10n.errorSomethingWentWrong);
      // Leaving the reader tries once more.
      if (_pages[chapterId] == page) _unsaved ??= unsaved;
    }
    if (firstFinish) {
      unawaited(
        maybeTrackProgressOnReadFetch(
          _ref.read,
          mangaId: mangaId,
          isRead: true,
          manual: false,
        ),
      );
      unawaited(
        noteChapterFinishedInReader(
          _ref,
          mangaId: mangaId,
          chapterId: chapterId,
        ),
      );
    }
    // Defer invalidation outside scroll/layout notifications to avoid writes during build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted) _ref.invalidate(readingHistoryProvider);
    });
    // Chapter providers stay as they are mid-read: remounting resets the
    // reader, so ReaderScreen refreshes them on exit.
  }
}

/// Keeps a [ReaderProgress] for this reading mode, and in the [ReaderSession]:
/// ReaderScreen saves before it refreshes the lists behind the reader.
ReaderProgress useReaderProgress(
  WidgetRef ref, {
  required String readerScanlatorGroup,
  required ObjectRef<List<LoadedReaderChapter>> loaded,
  required int openedChapterId,
  required int openedPage,
}) {
  final session = ReaderSession.maybeOf(ref.context);
  final progress = useMemoized(() {
    final recent = ref.read(recentChapterPagesProvider);
    for (final entry in loaded.value) {
      if (entry.chapterId == openedChapterId) recent.leave(entry.chapter);
    }
    return ReaderProgress._(
      ref,
      readerScanlatorGroup,
      loaded,
      (openedChapterId, openedPage),
      recent,
      before: session?.progress,
    );
  });
  session?.progress = progress;
  // Local mode reloads its lists once reading ends, not after every save.
  useEffect(() {
    LocalReaderSession.opened();
    // Nor do the screens switch between Server and Local meanwhile.
    final series = loaded.value.firstOrNull?.chapter.mangaId;
    final closed = ref
        .read(serverModeProvider.notifier)
        .readerOpened(
          syncs: !ref.read(importedFilesProvider).any((f) => f.id == series),
        );
    return () {
      LocalReaderSession.closed();
      closed();
    };
  }, const []);
  // Desktop window close may skip pop and dispose.
  useFlushProgressOnAppLifecycle(progress.flush);

  // Teardown can't touch ref, so what it needs is captured on each build.
  // Changing chapter replaces the route without a pop, so this is its save.
  final offline = ref.read(offlineActiveProvider);
  final database = offline ? ref.read(offlineDatabaseProvider) : null;
  final repository = ref.read(mangaBookRepositoryProvider);
  final queues = ref.read(readerProgressQueuesProvider);
  final incognito = ref.watch(incognitoModeProvider);
  final chapters = {
    for (final id in {for (final entry in loaded.value) entry.chapter.mangaId})
      id: ref.watch(mangaChapterListProvider(mangaId: id)).value,
  };
  final saveOnTeardown = useRef<VoidCallback?>(null);
  saveOnTeardown.value = () {
    progress._debounce?.cancel();
    final unsaved = progress._unsaved;
    if (unsaved == null || incognito) return;
    final (:chapterId, :page, :generation) = unsaved;
    final queue = queues.putIfAbsent(chapterId, ReaderProgressQueue.new);
    final last = progress._lastPage(chapterId);
    if (queue.syncing || queue.generation != generation || last < 0) return;
    final completed = page >= last;
    progress._leave(unsaved);
    final saving = queue.run(() async {
      if (queue.generation != generation) {
        return const AsyncValue<void>.data(null);
      }
      final result = await recordReadingProgressWithDependencies(
        offlineEnabled: offline,
        offlineDatabase: database,
        repository: repository,
        chapterId: chapterId,
        lastPageRead: page,
        isRead: completed,
        // A completion carries the same release expansion as a normal save.
        completionChapterIds: completed
            ? expandIdsForDuplicates(chapters[progress._mangaId(chapterId)], [
                chapterId,
              ])
            : null,
      );
      if (!result.hasError) progress._recent.unsent.remove(chapterId);
      return result;
    });
    progress._saves.add(saving.then((_) {}, onError: (_) {}));
  };
  useEffect(
    () =>
        () => saveOnTeardown.value?.call(),
    const [],
  );
  return progress;
}
