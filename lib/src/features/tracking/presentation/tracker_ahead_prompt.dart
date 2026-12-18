// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../global_providers/global_providers.dart';
import '../../../utils/extensions/custom_extensions.dart';
import '../../../widgets/popup_widgets/confirm_action.dart';
import '../../local_collection/data/local_library_bridge.dart';
import '../../manga_book/domain/chapter/chapter_model.dart';
import '../../manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import '../../manga_book/presentation/manga_details/controller/series_chapters.dart';
import '../../manga_book/widgets/chapter_actions/chapter_bulk_actions.dart';
import '../data/graphql/__generated__/query.graphql.dart';
import '../data/tracker_repository.dart';
import '../domain/tracker_ahead.dart';

/// Series whose trackers were asked on opening their page since launch.
final _askedOnOpen = <String>{};

/// Series being asked about now. Binding asks, and the page then sees a
/// tracked series and would ask again: one question at a time per series.
final _asking = <String>{};

/// Forgets which series were asked, for tests.
@visibleForTesting
void resetTrackerAheadPrompt() {
  _askedOnOpen.clear();
  _asking.clear();
}

String _seriesKey(bool local, int mangaId) =>
    '${local ? 'local' : 'server'}.$mangaId';

/// The tracker chapter last turned down for a series, so opening its page
/// asks again only once the tracker moves further.
String _declinedKey(String series) => 'trackerAheadDeclined.$series';

/// Asks the trackers once per launch when a series page opens.
Future<void> offerTrackerProgressOnOpen(
  BuildContext context,
  WidgetRef ref,
  int mangaId,
) async {
  final series = _seriesKey(ref.read(localLibraryActiveProvider), mangaId);
  if (!_askedOnOpen.add(series)) return;
  await offerTrackerProgress(context, ref, mangaId, fetch: true);
}

/// When a tracker [mangaId] is bound to has read further than this library,
/// asks to mark the chapters up to it read. [fetch] asks the trackers for
/// their progress first; [always] asks even about a chapter turned down
/// before, for when the user refreshed the tracker themself.
Future<void> offerTrackerProgress(
  BuildContext context,
  WidgetRef ref,
  int mangaId, {
  bool fetch = false,
  bool always = false,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final repo = container.read(trackerRepositoryProvider);
  final prefs = container.read(sharedPreferencesProvider);
  final series = _seriesKey(
    container.read(localLibraryActiveProvider),
    mangaId,
  );
  if (!_asking.add(series)) return;
  try {
    await _offer(
      context,
      ref,
      container,
      repo,
      prefs,
      series,
      mangaId,
      fetch: fetch,
      always: always,
    );
  } finally {
    _asking.remove(series);
  }
}

Future<void> _offer(
  BuildContext context,
  WidgetRef ref,
  ProviderContainer container,
  TrackerRepository repo,
  SharedPreferences prefs,
  String series,
  int mangaId, {
  required bool fetch,
  required bool always,
}) async {
  final found = await AsyncValue.guard(() async {
    final trackers = {
      for (final tracker in await container.read(trackersProvider.future))
        if (tracker.isLoggedIn) tracker.id: tracker.name,
    };
    if (trackers.isEmpty) return null;
    Future<List<Fragment$TrackRecordDto>> signedInRecords() async => [
      for (final record
          in await repo.getMangaTrackRecords(mangaId) ??
              const <Fragment$TrackRecordDto>[])
        if (trackers.containsKey(record.trackerId)) record,
    ];
    var records = await signedInRecords();
    if (records.isEmpty) return null;
    if (fetch) {
      // One tracker failing leaves the others to be compared.
      for (final record in records) {
        await AsyncValue.guard(() => repo.fetch(record.id));
      }
      records = await signedInRecords();
    }
    final chapters =
        container
            .read(
              seriesChaptersProvider(
                chapterListOf(mangaId, everyScanlator: true),
              ),
            )
            .chapters
            .value ??
        await container.read(mangaChapterListProvider(mangaId: mangaId).future);
    return trackerAhead(
      progress: [
        for (final record in records)
          (
            tracker: trackers[record.trackerId]!,
            chapter: record.lastChapterRead,
          ),
      ],
      chapters: chapters ?? const [],
      declined: always ? 0 : prefs.getDouble(_declinedKey(series)) ?? 0,
    );
  });
  final ahead = found.value;
  // A tracker or server that cannot be reached changes nothing here.
  if (ahead == null || !context.mounted) return;
  final chapter = trackerChapterLabel(ahead.chapter);
  final agreed = await confirmAction(
    context,
    title: context.l10n.trackerAheadTitle(ahead.tracker),
    message: context.l10n.trackerAheadMessage(ahead.tracker, chapter),
    action: context.l10n.markAsRead,
  );
  if (!agreed) {
    await prefs.setDouble(_declinedKey(series), ahead.chapter);
    return;
  }
  await prefs.remove(_declinedKey(series));
  if (!context.mounted) return;
  await markChaptersRead(
    context: context,
    ref: ref,
    chapters: ahead.unread,
    isRead: true,
    refresh: (_) => _reloadChapters(container, ahead.unread),
  );
}

/// The lists of the sources the marked chapters belong to, read again
/// without asking the sources for new chapters.
Future<void> _reloadChapters(
  ProviderContainer container,
  List<ChapterDto> chapters,
) => Future.wait([
  for (final id in {for (final chapter in chapters) chapter.mangaId})
    container.read(mangaChapterListProvider(mangaId: id).notifier).refresh(),
]);
