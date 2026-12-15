// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../widgets/app_bottom_sheet.dart';
import '../../../local_collection/presentation/local_ui.dart';
import '../../../manga_book/domain/manga/manga_model.dart';
import '../../../manga_book/domain/manga/source_group.dart';
import '../../domain/duplicate_matcher.dart';
import '../library/controller/source_groups.dart';
import '../library/widgets/sources_sheet.dart';

/// The duplicates that can be combined without asking which is which: the
/// same title or tracker entry, once per source. Each list leads with the
/// series read last, then the one with the most chapters.
List<List<MangaDto>> combinableDuplicates(
  List<DupGroup> groups,
  List<MangaDto> library,
  Map<int, SourceGroup> combined,
) {
  final byId = {for (final manga in library) manga.id: manga};
  int lastRead(MangaDto manga) =>
      int.tryParse(manga.user.lastReadChapter?.user.lastReadAt ?? '') ?? 0;
  return [
    for (final group in groups)
      // A title found in a description may only mention another series.
      if (!group.reasons.contains(DupReason.description))
        if ({
              for (final id in combinedLinks(group.memberIds, combined).keys)
                ?byId[id],
            }
            case final members
            when members.length > 1 &&
                // Two from one source are often two editions.
                {for (final manga in members) manga.sourceId}.length ==
                    members.length)
          [
            for (final id in group.memberIds) ?byId[id],
          ]..sort((a, b) {
            final byRead = lastRead(b).compareTo(lastRead(a));
            if (byRead != 0) return byRead;
            final bySize = b.chapters.totalCount.compareTo(
              a.chapters.totalCount,
            );
            return bySize != 0 ? bySize : a.id.compareTo(b.id);
          }),
  ];
}

/// Combines the [duplicates] the reader leaves ticked, with one undo for all.
Future<void> autoCombine(
  BuildContext context,
  List<List<MangaDto>> duplicates,
) async {
  // The page that asked may be gone before the links are saved.
  final container = ProviderScope.containerOf(context, listen: false);
  final texts = sourcesCombinedTexts(context);
  final chosen = await showAppBottomSheet<List<List<MangaDto>>>(
    context: context,
    builder: (_) => _AutoCombineSheet(duplicates: duplicates),
  );
  if (chosen == null || chosen.isEmpty) return;
  final groups = container.read(sourceGroupsProvider);
  final links = {
    for (final series in chosen)
      ...combinedLinks([for (final manga in series) manga.id], groups),
  };
  unawaited(
    saveSourceLinks(
      container,
      links,
      before: currentLinks(links.keys, groups),
      texts: texts,
    ),
  );
}

class _AutoCombineSheet extends HookWidget {
  const _AutoCombineSheet({required this.duplicates});

  final List<List<MangaDto>> duplicates;

  @override
  Widget build(BuildContext context) {
    final left = useState(const <int>{});
    final count = duplicates.length - left.value.length;
    final muted = context.theme.colorScheme.onSurfaceVariant;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSheetHeader(
          title: localText(context, 'Combine duplicates', 'Gabungkan duplikat'),
          showClose: false,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text(
            localText(
              context,
              'Each title becomes one entry. Untick the ones that differ.',
              'Tiap judul jadi satu entri. Lepas centang yang berbeda.',
            ),
            style: context.textTheme.bodyMedium?.copyWith(color: muted),
          ),
        ),
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            itemCount: duplicates.length,
            itemBuilder: (context, index) {
              final series = duplicates[index];
              return CheckboxListTile(
                contentPadding: const EdgeInsetsDirectional.only(
                  start: 20,
                  end: 12,
                ),
                title: Text(
                  series.first.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  sourceNamesOf(series).join(', '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.textTheme.bodySmall?.copyWith(color: muted),
                ),
                value: !left.value.contains(index),
                onChanged: (ticked) => left.value = ticked ?? false
                    ? ({...left.value}..remove(index))
                    : {...left.value, index},
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: count == 0
                ? null
                : () => Navigator.of(context).pop([
                    for (final (index, series) in duplicates.indexed)
                      if (!left.value.contains(index)) series,
                  ]),
            child: Text(
              localText(context, 'Combine ($count)', 'Gabungkan ($count)'),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
          child: TextButton(
            style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.l10n.cancel),
          ),
        ),
      ],
    );
  }
}
