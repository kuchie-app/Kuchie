// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:io';

import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../../history/presentation/history_controller.dart';
import '../../../../library/presentation/library/controller/library_manga_list.dart';
import '../../../data/manga_book/manga_book_repository.dart';
import '../../../domain/manga/manga_edits.dart';
import '../../upcoming/controller/upcoming_controller.dart';
import 'manga_details_controller.dart';

/// The cover the edit page saves with the rest.
sealed class CoverDraft {
  const CoverDraft();
}

class CoverUnchanged extends CoverDraft {
  const CoverUnchanged();
}

/// A cover found online or a pasted link.
class CoverFromLink extends CoverDraft {
  const CoverFromLink(this.url);
  final String url;
}

/// A cover from Photos or Files.
class CoverFromFile extends CoverDraft {
  const CoverFromFile(this.file);
  final File file;
}

/// Back to the source's cover.
class CoverFromSource extends CoverDraft {
  const CoverFromSource();
}

/// The meta writes that turn [source]'s current meta into [wanted]: only
/// keys whose value changes, null for a key to delete.
Map<String, String?> changedMeta(
  Map<String, String> current,
  Map<String, String?> wanted,
) => {
  for (final MapEntry(:key, :value) in wanted.entries)
    if (current[key] != value) key: value,
};

/// Every edit key and the reader's tags, cleared: the series as its source
/// gives it.
Map<String, String?> sourceDataMeta() => {
  for (final key in MangaEditKey.keys) key: null,
  userTagsMetaKey: null,
};

/// Saves [meta] and [cover] for [mangaId]. The details page shows the change
/// at once; the writes run after, and a failure puts the page back.
Future<bool> saveMangaEdits(
  ProviderContainer container, {
  required int mangaId,
  required Map<String, String> currentMeta,
  required Map<String, String?> meta,
  CoverDraft cover = const CoverUnchanged(),
  bool keepPhotoFile = false,
}) async {
  final details = mangaWithIdProvider(mangaId: mangaId);
  // Hold the auto-disposed details alive while the writes run.
  final keepAlive = container.listen(details, (_, _) {});
  try {
    container.read(details.notifier).showMeta(meta);
    final repository = container.read(mangaBookRepositoryProvider);
    if (meta.isNotEmpty) {
      await repository.saveMangaMeta(mangaId: mangaId, values: meta);
    }
    final photo = currentMeta[photoCoverMetaKey];
    switch (cover) {
      case CoverUnchanged():
        break;
      case CoverFromLink(:final url):
        await repository.setCustomCover(mangaId: mangaId, coverUrl: url);
        // A photo cover wins over a link, so it has to go.
        if (photo != null) {
          await repository.clearPhotoCover(mangaId: mangaId, photo: photo);
        }
      case CoverFromFile(:final file):
        await repository.setCoverFromFile(
          mangaId: mangaId,
          image: file,
          previousPhoto: photo,
        );
      case CoverFromSource():
        await repository.clearCustomCover(
          mangaId: mangaId,
          photo: keepPhotoFile ? null : photo,
        );
    }
    refreshEditedViews(
      container,
      mangaId,
      coverChanged: cover is! CoverUnchanged,
    );
    return true;
  } on Object {
    container.invalidate(details);
    return false;
  } finally {
    keepAlive.close();
  }
}

/// Lists that show the series' title, tags or cover fetch it again.
void refreshEditedViews(
  ProviderContainer container,
  int mangaId, {
  bool coverChanged = false,
}) {
  container
    ..invalidate(mangaWithIdProvider(mangaId: mangaId))
    ..invalidate(libraryMangaListProvider);
  if (!coverChanged) return;
  container
    ..invalidate(upcomingLibraryMangasProvider)
    ..invalidate(upcomingPastReleasesProvider)
    ..invalidate(readingHistoryProvider)
    ..invalidate(mangaReadingHistoryProvider)
    ..read(customCoverRevisionProvider.notifier).bump();
}
