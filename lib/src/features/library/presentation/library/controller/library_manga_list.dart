// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../../utils/crash/diagnostics.dart';
import '../../../../../utils/crash/redact_tokens.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../widgets/manga_cover/providers/manga_cover_providers.dart';
import '../../../../auth/data/auth_credentials_store.dart';
import '../../../../local_collection/data/local_library_bridge.dart';
import '../../../../manga_book/domain/manga/manga_model.dart';
import '../../../../offline/data/offline_cover_warmer.dart';
import '../../../../offline/data/offline_read_fallback.dart';
import '../../../../offline/data/offline_repository.dart';
import '../../../../offline/data/server_reachability.dart';
import '../../../../tracking/data/local/local_track_changes.dart';
import '../../../../tracking/data/local/local_tracker_repository.dart';
import '../../../data/category_repository.dart';
import '../../../data/default_category.dart';
import '../../../data/server_library_changes.dart';
import '../../category/controller/edit_category_controller.dart';

part 'library_manga_list.g.dart';

/// Whether a list came from this iPhone's catalog (true) or the server.
final _localLists = Expando<bool>();

/// Remembers which side [list] of series or categories came from.
void markLibrarySide(List<Object?> list, {required bool local}) =>
    _localLists[list] = local;

/// Whether [list] came from this iPhone's catalog.
bool ofLocalLibrary(List<Object?> list) => _localLists[list] ?? false;

bool _ofOtherSide(AsyncValue<List<Object?>?> list, {required bool local}) {
  final rows = list.value;
  return rows != null && (_localLists[rows] ?? local) != local;
}

/// Whether the Library still lists the other mode's series or categories
/// while this one's load, after a switch between Server and Local.
final librarySwitchingProvider =
    NotifierProvider.autoDispose<LibrarySwitching, bool>(LibrarySwitching.new);

class LibrarySwitching extends Notifier<bool> {
  @override
  bool build() {
    final local = ref.watch(localLibraryActiveProvider);
    bool waits(AsyncValue<List<Object?>?> list) =>
        list.isLoading && !list.hasError && _ofOtherSide(list, local: local);
    // All three load meanwhile, whichever comes first.
    final series = waits(ref.watch(libraryMangaListProvider));
    final categories = waits(ref.watch(categoryControllerProvider));
    final defaultId = ref.watch(defaultCategoryIdProvider);
    return series ||
        categories ||
        ((stateOrNull ?? false) && defaultId.isLoading && !defaultId.hasError);
  }
}

/// Whether the Library's rows still carry the other mode's numbers.
final libraryListsOtherSideProvider = Provider.autoDispose<bool>(
  (ref) => _ofOtherSide(
    ref.watch(libraryMangaListProvider),
    local: ref.watch(localLibraryActiveProvider),
  ),
);

/// Whether the Library's rows came from this iPhone, whichever mode is on.
final libraryRowsLocalProvider = Provider.autoDispose<bool>(
  (ref) =>
      ref.watch(localLibraryActiveProvider) !=
      ref.watch(libraryListsOtherSideProvider),
);

@riverpod
Future<List<MangaDto>?> libraryMangaList(Ref ref) async {
  // Local mode: this iPhone's catalog, in the same shape.
  if (ref.watch(localLibraryActiveProvider)) {
    final list = (await ref.watch(
      localLibraryIndexProvider.future,
    )).mangas.map((manga) => manga.withEdits()).toList();
    markLibrarySide(list, local: true);
    return list;
  }
  reloadOnServerLibraryChange(ref);
  // Tracking is Kuchie's own: its records replace the server's, and a
  // binding, status or score change here reloads the list.
  final trackers = ref.watch(serverTrackerRepositoryProvider);
  final tracksReady = trackers.ready();
  final trackChanges = ref
      .read(localTrackChangesProvider)
      .stream
      .where((change) => change.library)
      .listen((_) => ref.invalidateSelf());
  ref.onDispose(trackChanges.cancel);
  final sessionCurrent = watchAuthSession(ref);
  bool current() => ref.mounted && sessionCurrent();
  if (!current()) return null;
  final offlineDb = ref.watch(offlineReadDatabaseProvider);
  final categoryRepository = ref.watch(categoryRepositoryProvider);
  // Only the optional continue-reading button needs the costly first-unread query.
  final withFirstUnread = ref
      .watch(showContinueReadingButtonProvider)
      .ifNull(false);
  // Capture dependencies before awaiting; this provider may be disposed during the fetch.
  final reachability = ref.read(serverUnreachableProvider.notifier);
  final sync = ref.read(offlineSyncProvider);
  final coverWarmer = ref.read(offlineCoverWarmerProvider.notifier);
  // Capture generation before fetching to order this response against progress push acknowledgements.
  final fetchGen = sync?.syncGeneration ?? 0;
  // Never mirror catalog echoes: that reapplies unread corrections and loses timestamp/chapter details.
  var fromServer = false;
  final offlineFirst =
      ref.watch(viewOfflineNowProvider) || ref.watch(serverUnreachableProvider);
  final List<MangaDto>? list;
  try {
    list = await libraryWithOfflineFallback(
      fetch: () async {
        final r = await categoryRepository.getAllLibraryMangas(
          withFirstUnread: withFirstUnread,
        );
        fromServer = true;
        return r;
      },
      db: offlineDb,
      offlineEnabled: offlineDb != null,
      offlineFirst: offlineFirst,
      // Defer reachability changes until after build; Riverpod forbids provider writes during build.
      onReachability: (reachable) {
        Future(() {
          try {
            if (current()) {
              reachability.set(!reachable, reason: 'library-fetch');
            }
          } catch (_) {}
        });
      },
    );
  } catch (e) {
    // Connection errors bypass the provider-failure log.
    recordDiagnostic(
      redactTokens(
        '[${DateTime.now().toIso8601String()}] library-list: failed '
        'offlineFirst=$offlineFirst error=${e.runtimeType}: $e\n',
      ),
    );
    rethrow;
  }
  if (!current()) return null;
  recordDiagnostic(
    '[${DateTime.now().toIso8601String()}] library-list: '
    'source=${fromServer ? 'server' : 'catalog'} manga=${list?.length} '
    'offlineFirst=$offlineFirst\n',
  );
  if (list != null && fromServer) {
    if (sync != null) {
      for (final manga in list) {
        unawaited(sync.syncManga(manga, fetchedAtGen: fetchGen));
      }
      unawaited(sync.pruneRemovedLibraryManga(list));
    }
    // Warm covers even for unopened series so they remain available offline.
    unawaited(coverWarmer.warmLibraryCovers(list));
  }
  await tracksReady;
  if (!current()) return null;
  // The reader's edits show everywhere the library does; the raw rows above
  // are what the offline catalog keeps.
  final edited = list
      ?.map((manga) => trackers.withOwnRecords(manga).withEdits())
      .toList();
  if (edited != null) markLibrarySide(edited, local: false);
  return edited;
}

/// The library with the imported files, which Server mode keeps beside the
/// server's series; Local mode lists them among its own.
final libraryWithFilesProvider =
    Provider.autoDispose<AsyncValue<List<MangaDto>?>>((ref) {
      final library = ref.watch(libraryMangaListProvider);
      if (ref.watch(localLibraryActiveProvider)) return library;
      final files = ref.watch(importedFilesProvider);
      return files.isEmpty
          ? library
          : library.copyWithData(
              (rows) => rows == null ? null : [...rows, ...files],
            );
    });

/// Loads the library where no page may be holding the list, which is dropped
/// half-loaded without a listener. Null as soon as loading fails: its future
/// would wait through every retry.
Future<List<MangaDto>?> loadLibraryMangaList(
  ProviderContainer container,
) async {
  final loaded = Completer<List<MangaDto>?>();
  final list = container.listen(libraryMangaListProvider, (_, next) {
    if (loaded.isCompleted) return;
    if (next.hasError) {
      loaded.complete(null);
    } else if (!next.isLoading) {
      loaded.complete(next.value);
    }
  }, fireImmediately: true);
  try {
    return await loaded.future;
  } finally {
    list.close();
  }
}
