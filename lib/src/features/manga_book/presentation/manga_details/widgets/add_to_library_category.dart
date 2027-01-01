// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../constants/db_keys.dart';
import '../../../../../routes/router_config.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/misc/toast/toast.dart';
import '../../../../../utils/motion/reduce_motion.dart';
import '../../../../../widgets/popup_widgets/app_dialog.dart';
import '../../../../library/data/default_category.dart';
import '../../../../library/domain/category/category_model.dart';
import '../../../../library/domain/duplicate_entry_mapper.dart';
import '../../../../library/domain/duplicate_matcher.dart';
import '../../../../library/presentation/category/controller/edit_category_controller.dart';
import '../../../../library/presentation/library/controller/library_controller.dart';
import '../../../../library/presentation/library/controller/library_manga_list.dart';
import '../../../../library/presentation/library/controller/source_groups.dart';
import '../../../../library/presentation/library/widgets/sources_sheet.dart';
import '../../../../local_collection/data/local_library_bridge.dart';
import '../../../../local_collection/presentation/local_ui.dart';
import '../../../../offline/data/offline_download_providers.dart';
import '../../../data/manga_book/manga_book_repository.dart';
import '../../../domain/manga/manga_model.dart';
import '../../../domain/manga/source_group.dart';
import '../controller/manga_details_controller.dart';
import 'duplicate_manga_dialog.dart';
import 'migrate_duplicate.dart';

/// Adds [manga] to the library. Without a preferred category it asks where to
/// keep it, starting with nothing checked. Returns true once it shows as
/// added: it is saved behind the screen, and [onUndone] says that failed.
Future<bool> addMangaToLibraryWithCategory(
  WidgetRef ref,
  BuildContext context,
  MangaDto manga, {
  VoidCallback? onUndone,
  @visibleForTesting
  Future<bool> Function(MangaDto from, MangaDto to)? migrateDuplicate,
  @visibleForTesting
  void Function(BuildContext context, MangaDto manga)? openEntry,
}) async {
  // Capture the container so writes and invalidation survive details-page disposal.
  final container = ProviderScope.containerOf(context, listen: false);
  // Without a Library page open nothing else keeps the list while it loads,
  // and a list dropped halfway reads as one without duplicates.
  final library = container.listen(libraryMangaListProvider, (_, _) {});
  try {
    return await _addToLibrary(
      ref,
      container,
      context,
      manga,
      onUndone: onUndone,
      migrateDuplicate: migrateDuplicate,
      openEntry: openEntry,
    );
  } finally {
    library.close();
  }
}

Future<bool> _addToLibrary(
  WidgetRef ref,
  ProviderContainer container,
  BuildContext context,
  MangaDto manga, {
  VoidCallback? onUndone,
  Future<bool> Function(MangaDto from, MangaDto to)? migrateDuplicate,
  void Function(BuildContext context, MangaDto manga)? openEntry,
}) async {
  final repo = container.read(mangaBookRepositoryProvider);
  final mangaId = manga.id;
  // Load the categories while the duplicate check runs instead of after it.
  final categories = _pickableCategories(container);
  if (categories is Future<List<CategoryDto>>) categories.ignore();

  // What it is combined with, when the reader chose that over adding it apart.
  ({Map<int, SourceLink?> links, Map<int, SourceLink?> before})? combining;
  if (!await _passesDuplicateGate(
    ref,
    container,
    context,
    manga,
    migrateDuplicate: migrateDuplicate,
    openEntry: openEntry,
    onCombine: (picked) => combining = picked,
  )) {
    return false;
  }
  if (!context.mounted) return false;
  if (combining case (:final links, :final before)) {
    final texts = sourcesCombinedTexts(context);
    // Kept where the series it joins is kept.
    final beside = links.keys.firstWhere((id) => id != mangaId);
    _behindScreen(container, () async {
      await _changeLibrary(
        container,
        mangaId,
        LibraryPlace(inLibrary: true),
        write: () async {
          await repo.addMangaToLibrary(mangaId);
          final (defaultId, kept) = await (
            container.read(defaultCategoryIdProvider.future),
            repo.getMangaCategoryList(mangaId: beside),
          ).wait;
          for (final category in kept ?? const <CategoryDto>[]) {
            if (category.id != defaultId) {
              await repo.addMangaToCategory(mangaId, category.id);
            }
          }
        },
      );
      await saveSourceLinks(container, links, before: before, texts: texts);
    }, onUndone: onUndone);
    return true;
  }

  final filing = await askLibraryFiling(
    container,
    context,
    subtitle: manga.title,
    categories: categories,
  );
  if (filing == null) return false; // cancelled
  _behindScreen(
    container,
    () => _changeLibrary(
      container,
      mangaId,
      LibraryPlace(
        inLibrary: true,
        categories: filing.addTo.isEmpty ? null : filing.addTo.toSet(),
      ),
      write: () async {
        await repo.addMangaToLibrary(mangaId);
        await fileInCategories(repo, [mangaId], filing);
      },
    ),
    onUndone: onUndone,
  );
  return true;
}

/// Where series new to the library go: into [addTo] and out of
/// [removeFrom], which a server may have put them in by itself.
typedef LibraryFiling = ({List<int> addTo, List<int> removeFrom});

/// Where the reader keeps new series, by "Default category on add": asks
/// when it says to, once for however many are added. Null when cancelled.
Future<LibraryFiling?> askLibraryFiling(
  ProviderContainer container,
  BuildContext context, {
  required String subtitle,
  FutureOr<List<CategoryDto>>? categories,
}) async {
  final pref =
      container.read(libraryDefaultCategoryProvider) ??
      DBKeys.libraryDefaultCategory.initial;
  final options = switch (categories ?? _pickableCategories(container)) {
    final Future<List<CategoryDto>> loading => await loading,
    final List<CategoryDto> known => known,
  };
  if (!context.mounted) return null;
  if (options.any((c) => c.id == pref)) {
    return (addTo: [pref], removeFrom: const <int>[]);
  }
  // A deleted category preference falls through to the picker, not the uncategorized branch.
  if (pref == 0 || options.isEmpty) {
    return (addTo: const <int>[], removeFrom: const <int>[]);
  }
  final picked = await showLibraryCategoryPicker<int>(
    context,
    options: [for (final c in options) (id: c.id, name: c.name)],
    initial: const {},
    inLibrary: false,
    subtitle: subtitle,
    onEditCategories: () => const EditCategoriesRoute().push(context),
  );
  if (picked == null) return null;
  return (
    addTo: picked.toList(),
    removeFrom: [
      for (final c in options)
        if (!picked.contains(c.id)) c.id,
    ],
  );
}

/// Files [mangaIds], just added to the library, by [filing].
Future<void> fileInCategories(
  MangaBookRepository repo,
  List<int> mangaIds,
  LibraryFiling filing,
) async {
  final (:addTo, :removeFrom) = filing;
  if (mangaIds.isEmpty || addTo.isEmpty) return;
  if (mangaIds.length == 1 && addTo.length == 1 && removeFrom.isEmpty) {
    return repo.addMangaToCategory(mangaIds.single, addTo.single);
  }
  // One request sets the exact choice, including any server auto-assignment.
  await repo.updateMangasCategories(
    mangaIds,
    addTo: addTo,
    removeFrom: removeFrom,
  );
}

/// Shows where [manga] is kept, pre-checked. Changing the checks moves it
/// between categories; unchecking all of them removes it from the library.
Future<void> editMangaLibraryCategories(
  WidgetRef ref,
  BuildContext context,
  MangaDto manga,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final repo = container.read(mangaBookRepositoryProvider);
  final mangaId = manga.id;
  // The page already has both, so the picker opens with the tap.
  final (categories, current) = switch ((
    _pickableCategories(container),
    _categoriesOf(container, mangaId),
  )) {
    (final List<CategoryDto> all, final Set<int> own) => (all, own),
    (final all, final own) => await (Future.value(all), Future.value(own)).wait,
  };
  if (!context.mounted) return;

  if (categories.isEmpty) return removeFromLibraryAsked(context, mangaId);
  final before = current.intersection({for (final c in categories) c.id});
  final picked = await showLibraryCategoryPicker<int>(
    context,
    options: [for (final c in categories) (id: c.id, name: c.name)],
    initial: before,
    inLibrary: true,
    subtitle: manga.title,
    onEditCategories: () => const EditCategoriesRoute().push(context),
  );
  if (picked == null || !context.mounted) return;
  if (picked.isEmpty) {
    // Unchecking them all was the confirmation.
    return removeFromLibraryAsked(context, mangaId, confirmed: true);
  }
  final addTo = picked.difference(before).toList();
  final removeFrom = before.difference(picked).toList();
  if (addTo.isEmpty && removeFrom.isEmpty) return;
  _behindScreen(
    container,
    () => _changeLibrary(
      container,
      mangaId,
      LibraryPlace(inLibrary: true, categories: picked),
      write: () => repo.updateMangasCategories(
        [mangaId],
        addTo: addTo,
        removeFrom: removeFrom,
      ),
    ),
  );
}

/// Takes [mangaId] out of the library once the reader agrees; a combined
/// series asks which of its sources go.
Future<void> removeFromLibraryAsked(
  BuildContext context,
  int mangaId, {
  bool confirmed = false,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final group = container.read(sourceGroupsProvider)[mangaId];
  if (group != null) {
    final ids = await _pickSourcesToRemove(context, group);
    if (ids != null) {
      _behindScreen(
        container,
        () => removeCombinedSources(container, group, ids),
      );
    }
    return;
  }
  if (!confirmed && !await _confirmRemoval(context, mangaId)) return;
  _behindScreen(
    container,
    () => _changeLibrary(
      container,
      mangaId,
      LibraryPlace(inLibrary: false),
      write: () => removeMangaFromLibraryAndPurge(container, mangaId),
    ),
  );
}

/// Categories a series can be filed under; the default category is implicit.
/// At once when they are loaded, also while they load again.
FutureOr<List<CategoryDto>> _pickableCategories(ProviderContainer container) {
  List<CategoryDto> without(int? defaultId, List<CategoryDto>? categories) {
    if (defaultId == null) throw StateError('Default category unavailable');
    return [
      for (final c in categories ?? const <CategoryDto>[])
        if (c.id != defaultId) c,
    ];
  }

  final categories = container.read(categoryControllerProvider);
  final known = categories.value;
  // After another server was chosen the last one's are still there.
  if ((container.read(defaultCategoryIdProvider), known) case (
    AsyncData(value: final int defaultId),
    final known?,
  ) when categories is AsyncData || ofLocalLibrary(known)) {
    return without(defaultId, known);
  }
  return (
    container.read(defaultCategoryIdProvider.future),
    container.read(categoryControllerProvider.future),
  ).wait.then((loaded) => without(loaded.$1, loaded.$2));
}

/// The categories [mangaId] is in: from its open page, or else asked for.
FutureOr<Set<int>> _categoriesOf(ProviderContainer container, int mangaId) {
  final page = mangaWithIdProvider(mangaId: mangaId);
  final shown = container.read(page.exists)
      ? container.read(page.notifier).categories
      : null;
  return shown ??
      // Not before what was chosen last is saved.
      container.read(_libraryWritesProvider).run(() async {
        final list = await container
            .read(mangaBookRepositoryProvider)
            .getMangaCategoryList(mangaId: mangaId);
        return {for (final c in list ?? const <CategoryDto>[]) c.id};
      });
}

/// Library changes are saved one after the other, as they were chosen.
final _libraryWritesProvider = Provider((ref) => _LibraryWrites());

class _LibraryWrites {
  Future<void> _last = Future.value();

  Future<T> run<T>(Future<T> Function() write) {
    final result = _last.then((_) => write());
    _last = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}

/// Runs [save], which shows its change first, without holding up the screen.
void _behindScreen(
  ProviderContainer container,
  Future<void> Function() save, {
  VoidCallback? onUndone,
}) {
  final toast = container.read(toastProvider);
  unawaited(() async {
    final saved = await AsyncValue.guard(save);
    if (!saved.hasError) return;
    onUndone?.call();
    saved.showToastOnError(toast);
  }());
}

/// Shows [place] on the open series page at once, then saves it with [write];
/// if that fails the page goes back.
Future<void> _changeLibrary(
  ProviderContainer container,
  int mangaId,
  LibraryPlace place, {
  required Future<void> Function() write,
}) async {
  final page = mangaWithIdProvider(mangaId: mangaId);
  MangaWithId? open() =>
      container.read(page.exists) ? container.read(page.notifier) : null;

  open()?.showLibraryPlace(place);
  var saved = false;
  try {
    await container.read(_libraryWritesProvider).run(write);
    saved = true;
  } finally {
    open()?.libraryPlaceSaved(place, saved: saved);
  }
  container.invalidate(mangaCategoryListProvider(mangaId));
  container.invalidate(categoryControllerProvider);
  container.invalidate(libraryMangaListProvider);
}

/// Takes [ids] of a combined series out of the library. They stand alone
/// first, so adding one back later never combines it again by itself.
Future<void> removeCombinedSources(
  ProviderContainer container,
  SourceGroup group,
  Set<int> ids,
) async {
  final repo = container.read(mangaBookRepositoryProvider);
  await Future.wait([
    for (final id in ids)
      _changeLibrary(
        container,
        id,
        LibraryPlace(inLibrary: false),
        write: () async {
          await repo.saveMangaMeta(
            mangaId: id,
            values: const {sourceGroupMetaKey: null},
          );
          await removeMangaFromLibraryAndPurge(container, id);
        },
      ),
  ]);
  final left = group.mangaIds.toSet().difference(ids);
  if (left.length == 1) {
    await container.read(sourceLinkChangesProvider.notifier).save({
      left.single: null,
    });
  }
}

bool _inLocalMode(BuildContext context) => ProviderScope.containerOf(
  context,
  listen: false,
).read(localLibraryActiveProvider);

/// Asks to take the series [ids] out of the library, and says what happens to
/// their downloads: Local mode keeps them, Server mode deletes them, except
/// for imported files.
String removeFromLibraryPrompt(BuildContext context, Iterable<int> ids) {
  final count = ids.length;
  return _inLocalMode(context) || !ids.any(canBeServerId)
      ? localText(
          context,
          'Remove ${context.l10n.localEntryCount(count)} from your library? '
              'Downloaded chapters stay on this device.',
          'Hapus $count entri dari perpustakaan? '
              'Chapter yang diunduh tetap ada di perangkat ini.',
        )
      : context.l10n.duplicatesRemoveConfirm(count);
}

/// Asks which sources of a combined series leave the library.
Future<Set<int>?> _pickSourcesToRemove(
  BuildContext context,
  SourceGroup group,
) => showDialog<Set<int>>(
  context: context,
  builder: (dialogContext) => AdaptiveAppAlert(
    title: Text(context.l10n.removeFromLibrary),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _inLocalMode(context)
                ? localText(
                    context,
                    'Downloaded chapters stay on this device.',
                    'Chapter yang diunduh tetap ada di perangkat ini.',
                  )
                : localText(
                    context,
                    'This also deletes downloaded chapters on this device.',
                    'Chapter yang diunduh di perangkat ini ikut dihapus.',
                  ),
          ),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
            title: Text(
              localText(context, 'All sources', 'Semua source'),
              style: TextStyle(color: context.theme.colorScheme.error),
            ),
            onTap: () =>
                Navigator.of(dialogContext).pop(group.mangaIds.toSet()),
          ),
          for (final member in group.members)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              title: Text(
                localText(
                  context,
                  'Only ${member.sourceName}',
                  'Hanya ${member.sourceName}',
                ),
              ),
              onTap: () => Navigator.of(dialogContext).pop({member.mangaId}),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(dialogContext).pop(),
        child: Text(context.l10n.cancel),
      ),
    ],
  ),
  animationStyle: context.motionStyle,
);

Future<bool> _confirmRemoval(BuildContext context, int mangaId) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AdaptiveAppAlert(
        title: Text(context.l10n.removeFromLibrary),
        content: Text(removeFromLibraryPrompt(context, [mangaId])),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(context.l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(context.l10n.remove),
          ),
        ],
      ),
      animationStyle: context.motionStyle,
    ) ==
    true;

/// Allow adds on duplicate-check read failure; false means opened, migrated, or cancelled.
Future<bool> _passesDuplicateGate(
  WidgetRef ref,
  ProviderContainer container,
  BuildContext context,
  MangaDto manga, {
  Future<bool> Function(MangaDto from, MangaDto to)? migrateDuplicate,
  void Function(BuildContext context, MangaDto manga)? openEntry,
  required ValueChanged<
    ({Map<int, SourceLink?> links, Map<int, SourceLink?> before})
  >
  onCombine,
}) async {
  // A library page that is open already holds the list; fetching all of it
  // again was what made the button feel slow.
  final library =
      container.read(libraryMangaListProvider).value ??
      await loadLibraryMangaList(container);
  if (!context.mounted) return false;
  if (library == null) return true; // list unavailable ⇒ fail open

  final entries = library.map(dupEntryFromManga).toList();
  final candidate = dupEntryFromManga(manga);
  final titleHits = titleDuplicates(
    candidateId: manga.id,
    candidateTitle: manga.title,
    entries: entries,
  );
  final trackerHits = trackerDuplicates(
    candidateId: manga.id,
    candidatePairs: candidate.trackerPairs,
    entries: entries,
  );
  final hitIds = {
    ...titleHits.map((e) => e.id),
    ...trackerHits.map((e) => e.id),
  };
  if (hitIds.isEmpty) return true;

  final trackerNames = container.read(libraryTrackerNamesProvider);
  final migrate =
      migrateDuplicate ??
      (MangaDto from, MangaDto to) =>
          migrateDuplicateIntoCandidate(ref, context, from: from, to: to);
  final open =
      openEntry ??
      (BuildContext ctx, MangaDto target) =>
          MangaRoute(mangaId: target.id).push(ctx);

  final groups = sourceGroupsOf(
    library,
    changes: container.read(sourceLinkChangesProvider),
  );
  MangaDto? toOpen;
  var toCombine = const <MangaDto>[];
  final result = await showDialog<DuplicateDialogResult>(
    context: context,
    barrierDismissible: true, // barrier tap ⇒ null ⇒ cancel (below)
    builder: (_) => DuplicateMangaDialog(
      candidate: manga,
      duplicates: [
        for (final m in library)
          // A combined series is one match.
          if (hitIds.contains(m.id) &&
              !hitIds.contains(_earlierSource(groups[m.id], m.id, hitIds)))
            m,
      ],
      certainIds: trackerHits.map((e) => e.id).toSet(),
      trackerNameOf: (id) => trackerNames[id],
      onMigrate: (dup) => migrate(dup, manga),
      onCombine: (duplicates) => toCombine = duplicates,
      onOpenEntry: (m) => toOpen = m,
    ),
    animationStyle: context.motionStyle,
  );
  if (!context.mounted) return false;
  if (result == DuplicateDialogResult.openedEntry) {
    final target = toOpen;
    if (target != null) open(context, target);
    return false;
  }
  if (result == DuplicateDialogResult.combine) {
    final links = await pickSourceLinks(
      context,
      existing: toCombine,
      manga: manga,
      groups: groups,
    );
    if (links == null || !context.mounted) return false;
    onCombine((links: links, before: currentLinks(links.keys, groups)));
    return true;
  }
  return result == DuplicateDialogResult.addAnyway;
}

/// The source of [group] before [mangaId] that is among [ids] too.
int? _earlierSource(SourceGroup? group, int mangaId, Set<int> ids) => group
    ?.mangaIds
    .takeWhile((id) => id != mangaId)
    .where(ids.contains)
    .firstOrNull;

/// A category the picker offers: a server category id or a local category name.
typedef LibraryCategoryOption<T> = ({T id, String name});

/// Asks where a series is kept. Returns the checked ids, or null when
/// cancelled. While [inLibrary], an empty choice means removing the series.
Future<Set<T>?> showLibraryCategoryPicker<T>(
  BuildContext context, {
  required List<LibraryCategoryOption<T>> options,
  required Set<T> initial,
  required bool inLibrary,
  String? subtitle,
  VoidCallback? onEditCategories,
}) => showDialog<Set<T>>(
  context: context,
  animationStyle: context.motionStyle,
  builder: (_) => LibraryCategoryPicker<T>(
    options: options,
    initial: initial,
    inLibrary: inLibrary,
    subtitle: subtitle,
    onEditCategories: onEditCategories,
  ),
);

class LibraryCategoryPicker<T> extends HookWidget {
  const LibraryCategoryPicker({
    super.key,
    required this.options,
    required this.initial,
    required this.inLibrary,
    this.subtitle,
    this.onEditCategories,
  });

  final List<LibraryCategoryOption<T>> options;
  final Set<T> initial;
  final bool inLibrary;
  final String? subtitle;
  final VoidCallback? onEditCategories;

  @override
  Widget build(BuildContext context) {
    final selected = useState<Set<T>>({...initial});
    final removing = inLibrary && selected.value.isEmpty;
    final cs = context.theme.colorScheme;
    return AppDialogPanel(
      title: inLibrary ? context.l10n.editCategory : context.l10n.setCategories,
      subtitle: subtitle.isNotBlank ? subtitle : null,
      scrollContent: false,
      content: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: context.height * .6),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final option in options)
                CheckboxListTile(
                  controlAffinity: ListTileControlAffinity.leading,
                  value: selected.value.contains(option.id),
                  title: Text(option.name),
                  onChanged: (value) {
                    final next = {...selected.value};
                    value.ifNull()
                        ? next.add(option.id)
                        : next.remove(option.id);
                    selected.value = next;
                  },
                ),
            ],
          ),
        ),
      ),
      actions: [
        if (onEditCategories != null)
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              onEditCategories!();
            },
            child: Text(context.l10n.edit),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.l10n.cancel),
        ),
        TextButton(
          // Adding needs a category; while in the library, none means remove.
          onPressed: !inLibrary && selected.value.isEmpty
              ? null
              : () => Navigator.pop(context, selected.value),
          style: removing
              ? TextButton.styleFrom(foregroundColor: cs.error)
              : null,
          child: Text(
            removing
                ? context.l10n.removeFromLibrary
                : inLibrary
                ? context.l10n.save
                : context.l10n.addToLibrary,
          ),
        ),
      ],
    );
  }
}
