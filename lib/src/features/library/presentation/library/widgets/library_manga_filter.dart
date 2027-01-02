// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/theme/brand.dart';
import '../../../../../widgets/panel/panel_rows.dart';
import '../../../../tracking/data/tracker_repository.dart';
import '../../../domain/category/category_model.dart';
import '../../category/controller/edit_category_controller.dart';
import '../controller/category_library_options.dart';
import '../controller/library_controller.dart';
import '../controller/library_manga_list.dart';
import 'library_filter_content.dart';

/// The filters with more to choose from than fits a row: each opens its own
/// list inside the panel.
enum LibraryFilterPage {
  status,
  source,
  categories,
  tags;

  String title(BuildContext context) => switch (this) {
    status => context.l10n.trackStatus,
    source => context.l10n.source,
    categories => context.l10n.categories,
    tags => context.l10n.tags,
  };
}

/// The names a filter shows, and after a minus those it hides.
String? _summary(Iterable<String> shown, Iterable<String> hidden) =>
    shown.isEmpty && hidden.isEmpty
    ? null
    : [...shown, for (final name in hidden) '−$name'].join(', ');

class LibraryMangaFilter extends ConsumerWidget {
  const LibraryMangaFilter({super.key, required this.onOpen});

  final ValueChanged<LibraryFilterPage> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trackers = ref.watch(loggedInTrackersProvider).value ?? const [];
    return PanelScroll(
      key: const PageStorageKey('library-filter'),
      children: [
        PanelCard(
          children: [
            for (final filter in watchLibraryTriFilters(context, ref))
              PanelFilterRow(
                title: filter.heading,
                provider: filter.provider,
                onChanged: filter.onChanged,
                yes: filter.yes,
                no: filter.no,
              ),
          ],
        ),
        PanelCard(
          children: [
            PanelRow(
              title: context.l10n.minimumRating,
              trailing: const LibraryRatingStars(gap: 5),
              onTap: null,
              enabled: true,
            ),
            for (final page in LibraryFilterPage.values)
              _PageRow(page: page, onOpen: () => onOpen(page)),
          ],
        ),
        if (trackers.isNotEmpty) ...[
          PanelHeading(context.l10n.filterTracked),
          PanelCard(
            children: [
              for (final tracker in trackers)
                PanelFilterRow(
                  title: tracker.name,
                  provider: activeLibraryOptionsProvider.select(
                    (v) => v.trackers?[tracker.id],
                  ),
                  onChanged: (next) => ref
                      .read(activeLibraryOptionsProvider.notifier)
                      .tracker(tracker.id, next),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _PageRow extends ConsumerWidget {
  const _PageRow({required this.page, required this.onOpen});

  final LibraryFilterPage page;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = switch (page) {
      LibraryFilterPage.status => _entries(context, ref, 'status'),
      LibraryFilterPage.source => _entries(context, ref, 'source'),
      LibraryFilterPage.categories => _categories(ref),
      LibraryFilterPage.tags => _tags(ref),
    };
    return PanelRow(
      title: page.title(context),
      value: summary ?? context.l10n.filterStateAny,
      active: summary != null,
      onTap: onOpen,
    );
  }

  String? _entries(BuildContext context, WidgetRef ref, String kind) {
    final chosen = ref.watch(
      activeLibraryOptionsProvider.select(
        (v) => (kind == 'status' ? v.status : v.source) ?? const {},
      ),
    );
    if (chosen.values.every((value) => value == null)) return null;
    // Only with a filter set: the names are looked up in the whole library.
    final names = Map.fromEntries(
      libraryEntryLabels(
        context,
        kind,
        ref.watch(libraryMangaListProvider).value ?? const [],
      ),
    );
    Iterable<String> named(bool wanted) => chosen.entries
        .where((entry) => entry.value == wanted)
        .map((entry) => names[entry.key] ?? entry.key);
    return _summary(named(true), named(false));
  }

  String? _categories(WidgetRef ref) {
    if (!ref.watch(libraryFilterCategoriesProvider).ifNull(false)) return null;
    final names = {
      for (final category
          in ref.watch(categoryControllerProvider).value ??
              const <CategoryDto>[])
        '${category.id}': category.name,
    };
    Iterable<String> named(List<String>? ids) =>
        (ids ?? const <String>[]).map((id) => names[id] ?? id);
    return _summary(
      named(ref.watch(libraryFilterCategoriesIncludeProvider)),
      named(ref.watch(libraryFilterCategoriesExcludeProvider)),
    );
  }

  String? _tags(WidgetRef ref) {
    if (!ref.watch(libraryFilterTagsProvider).ifNull(false)) return null;
    return _summary(
      ref.watch(libraryFilterTagsIncludeProvider) ?? const [],
      ref.watch(libraryFilterTagsExcludeProvider) ?? const [],
    );
  }
}

/// The list [page] chooses from, over the whole panel.
class LibraryFilterPageView extends StatelessWidget {
  const LibraryFilterPageView({super.key, required this.page});

  final LibraryFilterPage page;

  @override
  Widget build(BuildContext context) => switch (page) {
    LibraryFilterPage.status => const _EntryPage(kind: 'status'),
    LibraryFilterPage.source => const _EntryPage(kind: 'source'),
    LibraryFilterPage.categories => const _CategoryPage(),
    LibraryFilterPage.tags => const _TagPage(),
  };
}

typedef _Choice = ({String label, bool? value, int? count, VoidCallback onTap});

/// Any first, then every name: a tap shows only those, a second one hides
/// them, a third leaves them alone again.
class _ChoiceList extends StatelessWidget {
  const _ChoiceList({
    required this.anyLabel,
    required this.any,
    required this.onAny,
    required this.count,
    required this.choiceAt,
  });

  final String anyLabel;
  final bool any;
  final VoidCallback onAny;
  final int count;
  final _Choice Function(int index) choiceAt;

  @override
  Widget build(BuildContext context) => PanelScroll(
    slivers: [
      SliverPanelCard(
        itemCount: count + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return PanelCheckRow(title: anyLabel, chosen: any, onTap: onAny);
          }
          final choice = choiceAt(index - 1);
          final colors = context.theme.colorScheme;
          return PanelRow(
            title: choice.label,
            chosen: choice.value == true,
            destructive: choice.value == false,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 10,
              children: [
                if (choice.count case final count?)
                  Text(
                    '$count',
                    style: context.theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                SizedBox(
                  width: 20,
                  child: switch (choice.value) {
                    null => null,
                    true => Icon(
                      FluentIcons.checkmark_20_filled,
                      size: 20,
                      color: context.theme.brightAccent,
                      semanticLabel: context.l10n.filterStateIncluded,
                    ),
                    false => Icon(
                      FluentIcons.dismiss_20_filled,
                      size: 20,
                      color: colors.error,
                      semanticLabel: context.l10n.filterStateExcluded,
                    ),
                  },
                ),
              ],
            ),
            onTap: choice.onTap,
          );
        },
      ),
    ],
  );
}

class _EntryPage extends HookConsumerWidget {
  const _EntryPage({required this.kind});

  final String kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final options = ref.watch(activeLibraryOptionsProvider);
    final chosen =
        (kind == 'status' ? options.status : options.source) ?? const {};
    final library = ref.watch(libraryMangaListProvider).value ?? const [];
    final entries = useMemoized(
      () => libraryEntryLabels(context, kind, library),
      [library, Localizations.localeOf(context)],
    );
    final notifier = ref.read(activeLibraryOptionsProvider.notifier);
    return _ChoiceList(
      anyLabel: context.l10n.filterStateAny,
      any: chosen.values.every((value) => value == null),
      onAny: () {
        for (final entry in chosen.entries) {
          if (entry.value != null) notifier.entryFilter(kind, entry.key, null);
        }
      },
      count: entries.length,
      choiceAt: (index) {
        final MapEntry(:key, value: label) = entries[index];
        return (
          label: label,
          value: chosen[key],
          count: null,
          onTap: () =>
              notifier.entryFilter(kind, key, nextFilterValue(chosen[key])),
        );
      },
    );
  }
}

class _CategoryPage extends ConsumerWidget {
  const _CategoryPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categories = ref.watch(categoryControllerProvider).value ?? const [];
    final on = ref.watch(libraryFilterCategoriesProvider).ifNull(false);
    Set<String> ids(List<String>? saved) => {if (on) ...?saved};
    final shown = ids(ref.watch(libraryFilterCategoriesIncludeProvider));
    final hidden = ids(ref.watch(libraryFilterCategoriesExcludeProvider));
    void save(Set<String> shown, Set<String> hidden) {
      ref
          .read(libraryFilterCategoriesIncludeProvider.notifier)
          .update(shown.toList());
      ref
          .read(libraryFilterCategoriesExcludeProvider.notifier)
          .update(hidden.toList());
      ref
          .read(libraryFilterCategoriesProvider.notifier)
          .update(shown.isNotEmpty || hidden.isNotEmpty);
    }

    return _ChoiceList(
      anyLabel: context.l10n.anyCategory,
      any: shown.isEmpty && hidden.isEmpty,
      onAny: () => save(const {}, const {}),
      count: categories.length,
      choiceAt: (index) {
        final category = categories[index];
        final id = '${category.id}';
        final value = shown.contains(id)
            ? true
            : hidden.contains(id)
            ? false
            : null;
        return (
          label: category.name,
          value: value,
          count: null,
          onTap: () {
            final next = nextFilterValue(value);
            save(
              {...shown.where((other) => other != id), if (next == true) id},
              {...hidden.where((other) => other != id), if (next == false) id},
            );
          },
        );
      },
    );
  }
}

class _TagPage extends HookConsumerWidget {
  const _TagPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = useTextEditingController();
    final query = useValueListenable(controller).text;
    final data = useLibraryTagFilter(ref, query);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: TextField(
            controller: controller,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: context.l10n.searchTags,
              prefixIcon: const Icon(FluentIcons.search_24_regular, size: 20),
              suffixIcon: query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: MaterialLocalizations.of(
                        context,
                      ).deleteButtonTooltip,
                      onPressed: controller.clear,
                      icon: const Icon(
                        FluentIcons.dismiss_circle_24_filled,
                        size: 20,
                      ),
                    ),
              filled: true,
              fillColor: context.theme.colorScheme.surfaceContainer,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
            ),
          ),
        ),
        Expanded(
          child: data.isLoading
              ? const Center(child: CircularProgressIndicator())
              : _ChoiceList(
                  anyLabel: context.l10n.allTags,
                  any: !data.hasSelection,
                  onAny: data.clear,
                  count: data.tags.length,
                  choiceAt: (index) {
                    final tag = data.tags[index];
                    return (
                      label: tag,
                      value: data.stateFor(tag),
                      count: data.hasCounts
                          ? data.counts[tag.toLowerCase()] ?? 0
                          : null,
                      onTap: () => data.toggle(tag),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
