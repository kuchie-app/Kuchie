// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:collection/collection.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../constants/app_sizes.dart';
import '../../../../routes/navigation.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../widgets/desktop/desktop_top_bar.dart';
import '../../../../widgets/emoticons.dart';
import '../../../../widgets/ios/apple_glass_toolbar.dart';
import '../../../../widgets/kuchie_face.dart';
import '../../../../widgets/manga_cover/grid/manga_cover_grid_tile.dart';
import '../../../../widgets/search_field.dart';
import '../../../../widgets/shell/detail_navigation_shell_screen.dart';
import '../../../local_collection/data/local_library_bridge.dart';
import '../../../local_collection/presentation/local_ui.dart';
import '../../../manga_book/domain/manga/manga_model.dart';
import '../../../settings/widgets/settings_group_card/settings_group_card.dart';
import '../../domain/duplicate_matcher.dart';
import 'controller/library_manga_list.dart';
import 'controller/source_groups.dart';
import 'widgets/sources_sheet.dart';

/// Lets the reader pick what to combine series [mangaId] with: any other
/// series of the library, or another source's copy found by searching.
Future<void> openCombinePicker(
  BuildContext context, {
  required int mangaId,
  required String title,
}) async {
  final elsewhere = await Navigator.of(context).push<String>(
    MaterialPageRoute(
      builder: (_) => CombinePickerScreen(mangaId: mangaId, title: title),
    ),
  );
  // Adding what the search finds offers to combine the two.
  if (elsewhere != null && context.mounted) {
    openGlobalSearch(context, query: elsewhere);
  }
}

/// How likely [other] is the same series as [title]: 1 for the same title, 0
/// for one that shares little. Both are normalized.
@visibleForTesting
double titleLikeness(String title, String other) {
  if (title.isEmpty || other.isEmpty) return 0;
  if (title == other) return 1;
  final words = title.split(' ').toSet();
  final others = other.split(' ').toSet();
  final shared = words.intersection(others);
  // One short word in common says nothing.
  if (shared.map((word) => word.length).sum < 5) return 0;
  final likeness = 2 * shared.length / (words.length + others.length);
  return likeness < .5 ? 0 : likeness * .99;
}

typedef _Entry = ({MangaDto manga, List<String> titles, String text});

class CombinePickerScreen extends HookConsumerWidget {
  const CombinePickerScreen({
    super.key,
    required this.mangaId,
    required this.title,
  });

  final int mangaId;
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = useState('');
    final searchOpen = useState(false);
    final controller = useTextEditingController();
    final rows = ref.watch(libraryMangaListProvider).value;
    final entries = ref.watch(libraryEntriesProvider);
    final group = ref.watch(sourceGroupProvider(mangaId));
    final library = useMemoized(() {
      final own = {mangaId, ...?group?.mangaIds};
      return [
        for (final manga in entries(rows ?? const []))
          if (!own.contains(manga.id))
            (
              manga: manga,
              titles: [
                for (final title in [manga.title, ...manga.altTitles])
                  normalizeTitle(title),
              ],
              // What a search looks through.
              text: normalizeTitle(
                [
                  manga.title,
                  ...manga.altTitles,
                  ?manga.author,
                  ?manga.source?.name,
                ].join(' '),
              ),
            ),
      ]..sort((a, b) => a.titles.first.compareTo(b.titles.first));
    }, [rows, entries, group, mangaId]);
    final similar = useMemoized(() {
      final wanted = normalizeTitle(title);
      final likeness = {
        for (final entry in library)
          entry: entry.titles.map((other) => titleLikeness(wanted, other)).max,
      };
      return likeness.entries
          .where((entry) => entry.value > 0)
          .sorted((a, b) => b.value.compareTo(a.value))
          .take(3)
          .map((entry) => entry.key)
          .toList();
    }, [library, title]);
    final words = normalizeTitle(query.value).split(' ');
    final searching = query.value.isNotBlank;
    final found = searching
        ? [
            for (final entry in library)
              if (words.every(entry.text.contains)) entry,
          ]
        : library;

    Future<void> combine(MangaDto manga) async {
      final own = ref
          .read(libraryMangaListProvider)
          .value
          ?.firstWhereOrNull((row) => row.id == mangaId);
      if (own == null) return;
      final combined = await combineSources(context, [own, manga]);
      if (combined && context.mounted) Navigator.of(context).pop();
    }

    void openSearch() => searchOpen.value = true;
    void closeSearch() {
      controller.clear();
      query.value = '';
      searchOpen.value = false;
    }

    final searchLabel = localText(
      context,
      'Search your library',
      'Cari di library',
    );
    final search = searchOpen.value
        ? SearchField(
            controller: controller,
            hintText: searchLabel,
            onChanged: (text) => query.value = text ?? '',
            onClose: closeSearch,
            closesOnBack: true,
          )
        : null;
    final pageTitle = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(localText(context, 'Combine with', 'Gabungkan dengan')),
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.textTheme.bodySmall?.copyWith(
            color: context.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );

    Widget heading(String text) => SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 8),
        child: Semantics(
          header: true,
          child: Text(text, style: context.textTheme.titleMedium),
        ),
      ),
    );
    Widget covers(List<_Entry> entries) => SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      sliver: SliverGrid.builder(
        gridDelegate: const MangaCoverGridDelegate(
          minCrossAxisExtent: 108,
          mainAxisSpacing: 8,
          titleExtent: kGridTitleExtent + 18,
        ),
        itemCount: entries.length,
        itemBuilder: (context, index) => _SeriesCover(
          key: ValueKey(entries[index].manga.id),
          manga: entries[index].manga,
          onTap: () => combine(entries[index].manga),
        ),
      ),
    );
    // Another copy may not be in the library yet.
    final elsewhere = SliverToBoxAdapter(
      child: ListTile(
        leading: const Icon(FluentIcons.globe_search_24_regular),
        title: Text(
          localText(context, 'Find in other sources', 'Cari di source lain'),
        ),
        trailing: const RowChevron(),
        onTap: () =>
            Navigator.of(context).pop(searching ? query.value.trim() : title),
      ),
    );
    final actions = [
      if (search == null)
        AppleGlassToolbarButton(
          id: 'combine-search',
          symbol: 'magnifyingglass',
          label: searchLabel,
          fallbackIcon: FluentIcons.search_24_regular,
          onPressed: openSearch,
        ),
    ];
    final topBar = showsMergedTopBar(context);
    return titleTopBarSlot(
      topBar: topBar,
      leading: search == null ? detailNavigationBackButton(context) : null,
      title: search ?? pageTitle,
      actions: actions,
      child: Scaffold(
        // An open search takes the whole bar, as on a source's page.
        appBar: topBar
            ? null
            : search != null
            ? AppBar(
                automaticallyImplyLeading: false,
                titleSpacing: kAppleGlassSearchBarSpacing,
                title: search,
              )
            : detailNavigationAppBar(
                context,
                title: pageTitle,
                actions: actions,
              ),
        body: rows == null
            ? const Center(child: CircularProgressIndicator())
            : CustomScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  if (searching) ...[
                    const SliverPadding(padding: EdgeInsets.only(top: 8)),
                    if (found.isEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Emoticons(
                            face: KuchieFace.noResults,
                            title: context.l10n.noSearchResults,
                          ),
                        ),
                      )
                    else
                      covers(found),
                    elsewhere,
                  ] else ...[
                    if (similar.isNotEmpty) ...[
                      heading(
                        localText(
                          context,
                          'Similar titles',
                          'Judul yang mirip',
                        ),
                      ),
                      covers(similar),
                    ],
                    elsewhere,
                    if (library.isNotEmpty) ...[
                      heading(
                        localText(context, 'Your library', 'Library kamu'),
                      ),
                      covers(library),
                    ],
                  ],
                  SliverPadding(
                    padding: EdgeInsets.only(
                      bottom: MediaQuery.paddingOf(context).bottom + 16,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// A cover as the library shows it, with where it comes from: copies of one
/// series often share the cover and the title.
class _SeriesCover extends ConsumerWidget {
  const _SeriesCover({super.key, required this.manga, required this.onTap});

  final MangaDto manga;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sources = ref.watch(
      sourceGroupsProvider.select((groups) => groups[manga.id]?.members.length),
    );
    return MangaCoverGridTile(
      manga: manga,
      coverImage: ref.watch(localLibraryActiveProvider)
          ? ref.watch(localLibraryCoversProvider)?.of(manga.id)
          : null,
      showBadges: false,
      showDarkOverlay: false,
      titleBelow: true,
      subtitle: sources == null
          ? manga.source?.displayName ?? context.l10n.unknownSource
          : localText(context, '$sources sources', '$sources source'),
      onPressed: onTap,
    );
  }
}
