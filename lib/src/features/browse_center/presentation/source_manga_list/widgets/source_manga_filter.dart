// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../widgets/app_bottom_sheet.dart';
import '../../../../../widgets/panel/panel_rows.dart';
import '../../../domain/filter/filter_model.dart';
import '../controller/source_filter_changes.dart';
import '../controller/source_manga_controller.dart';
import 'filter_to_widget.dart';
import 'saved_source_searches.dart';

class SourceMangaFilter extends HookConsumerWidget {
  const SourceMangaFilter({
    super.key,
    this.currentQuery,
    this.onSavedSearchSelected,
    required this.sourceId,
    required this.appliedChanges,
    required this.onSubmitted,
    required this.onReset,
    this.inSheet = false,
  });
  final String? Function()? currentQuery;
  final void Function(String?, List<FilterChange>)? onSavedSearchSelected;
  final String sourceId;
  final List<FilterChange> appliedChanges;
  final ValueChanged<List<FilterChange>?> onSubmitted;
  final VoidCallback onReset;
  final bool inSheet;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filters =
        ref.watch(baseSourceMangaFilterListProvider(sourceId)).value ??
        const <Filter>[];
    final filterChangeMap = useSourceFilterChanges(filters, appliedChanges);
    final resetCount = useState(0);

    List<FilterChange> currentChanges() => [
      for (final changes in filterChangeMap.value.values) ...changes,
    ];

    final actions = OverflowBar(
      spacing: 8,
      overflowSpacing: 4,
      overflowAlignment: OverflowBarAlignment.end,
      alignment: MainAxisAlignment.spaceBetween,
      children: [
        TextButton(
          onPressed: () {
            onReset();
            filterChangeMap.value = const {};
            resetCount.value++;
          },
          child: Text(context.l10n.reset),
        ),
        FilledButton(
          onPressed: () => onSubmitted(currentChanges()),
          child: Text(
            inSheet ? context.l10n.applyFilters : context.l10n.filter,
          ),
        ),
      ],
    );

    final hasSavedSearches = onSavedSearchSelected != null;
    final filterCount = filters.length + (hasSavedSearches ? 1 : 0);
    Widget filterAt(int index) {
      if (index == 0 && hasSavedSearches) {
        return SavedSourceSearches(
          sourceId: sourceId,
          currentQuery: currentQuery ?? () => null,
          currentChanges: currentChanges,
          onSelected: onSavedSearchSelected!,
        );
      }
      final filterIndex = hasSavedSearches ? index - 1 : index;
      return FilterToWidget(
        key: ValueKey((filterIndex, filters[filterIndex], resetCount.value)),
        filter: filters[filterIndex],
        currentChanges: filterChangeMap.value[filterIndex] ?? const [],
        inSheet: inSheet,
        onChanged: (changes) {
          filterChangeMap.value = {
            ...filterChangeMap.value,
            filterIndex: [
              for (final filter in changes)
                filter.copyWith(position: filterIndex),
            ],
          };
        },
      );
    }

    final sections = inSheet
        ? [
            if (hasSavedSearches) PanelCard(children: [filterAt(0)]),
            for (final section in _sectionsOf(filters))
              Column(
                key: ValueKey((section.rows.firstOrNull, section.name)),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (section.name case final name?) PanelHeading(name),
                  PanelCard(
                    children: [
                      for (final row in section.rows)
                        filterAt(hasSavedSearches ? row + 1 : row),
                    ],
                  ),
                ],
              ),
          ]
        : null;
    final rowCount = sections?.length ?? filterCount;

    Widget list({Widget? header, Widget? footer}) => ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: ListView.builder(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: inSheet ? const EdgeInsets.only(top: 4) : null,
        itemBuilder: (_, index) {
          if (header != null && index == 0) return header;
          final filterIndex = header == null ? index : index - 1;
          if (footer != null && filterIndex == rowCount) return footer;
          return sections?[filterIndex] ?? filterAt(filterIndex);
        },
        itemCount:
            rowCount + (header == null ? 0 : 1) + (footer == null ? 0 : 1),
      ),
    );

    if (!inSheet) {
      return Scaffold(
        appBar: PreferredSize(
          preferredSize: const Size.fromHeight(kToolbarHeight),
          child: Padding(padding: const EdgeInsets.all(8), child: actions),
        ),
        body: list(),
      );
    }

    final header = AppSheetHeader(
      title: context.l10n.unifiedSearchFiltersSection,
    );
    final footer = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Divider(height: 1, color: context.colorScheme.outlineVariant),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
          child: ButtonTheme(
            materialTapTargetSize: MaterialTapTargetSize.padded,
            child: actions,
          ),
        ),
      ],
    );
    return FractionallySizedBox(
      heightFactor: 0.82,
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxHeight <
              MediaQuery.textScalerOf(context).scale(170)) {
            return list(header: header, footer: footer);
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              Expanded(child: list()),
              footer,
            ],
          );
        },
      ),
    );
  }
}

/// Which filters share a card: a name or a line in the source's own list
/// starts the next one.
List<({String? name, List<int> rows})> _sectionsOf(List<Filter> filters) {
  final sections = <({String? name, List<int> rows})>[];
  String? name;
  var rows = <int>[];
  void close() {
    if (rows.isNotEmpty || name != null) {
      sections.add((name: name, rows: rows));
    }
    name = null;
    rows = [];
  }

  for (final (index, filter) in filters.indexed) {
    switch (filter) {
      case FilterSeparator():
        close();
      case FilterHeader(name: final title):
        if (title.isBlank) continue;
        // Two notes in a row stand under each other.
        if (rows.isNotEmpty) close();
        name = name == null ? title : '$name\n$title';
      default:
        rows.add(index);
    }
  }
  close();
  return sections;
}
