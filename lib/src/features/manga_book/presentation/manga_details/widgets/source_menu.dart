// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/motion/reduce_motion.dart';
import '../../../../../widgets/ios/apple_glass_popup_button.dart';
import '../../../../library/presentation/library/combine_picker_screen.dart';
import '../../../../library/presentation/library/controller/source_groups.dart';
import '../../../../library/presentation/library/widgets/sources_sheet.dart';
import '../../../../local_collection/presentation/local_ui.dart';
import '../../../domain/chapter/chapter_model.dart';
import '../../../domain/manga/manga_model.dart';
import '../../../domain/manga/source_group.dart';
import '../controller/manga_details_controller.dart';
import '../controller/series_chapters.dart';

/// Opens the sheet that orders, separates and adds the sources of [group].
void openEditSources(
  BuildContext context,
  SourceGroup group, {
  required String title,
}) => editSources(
  context,
  group,
  onAddSource: () =>
      openCombinePicker(context, mangaId: group.main.mangaId, title: title),
);

/// The sources whose page a tap on WebView can mean; empty when there is only
/// one to open: the series' own, or that of the source shown.
List<SourceMember> webViewSources(WidgetRef ref, int mangaId) =>
    ref.watch(pickedSourceProvider(mangaId)) != null
    ? const []
    : ref.watch(sourceGroupProvider(mangaId))?.members ?? const [];

/// What [webViewSources] are called in a menu, with the language where the
/// sources differ in it.
String webViewSourceLabel(List<SourceMember> sources, SourceMember source) {
  final differ = sources.any(
    (other) => !sameSourceLanguage(source.language, other.language),
  );
  return [
    source.sourceName,
    if (differ) ?sourceLanguageName(source.language),
  ].join(' · ');
}

/// "2 sources" in place of a combined series' source name; null for others.
String? sourceCountLabel(BuildContext context, WidgetRef ref, int mangaId) {
  final count = ref.watch(
    sourceGroupProvider(mangaId).select((group) => group?.members.length),
  );
  return count == null
      ? null
      : localText(context, '$count sources', '$count source');
}

/// Where a chapter of a combined series comes from, or in a list of one
/// source, where it was read instead. Its scanlator for any other series.
String? chapterSourceLabel(
  BuildContext context,
  WidgetRef ref,
  int mangaId,
  ChapterDto chapter,
) {
  final scanlator = chapter.scanlator.isNotBlank ? chapter.scanlator : null;
  final group = ref.watch(sourceGroupProvider(mangaId));
  if (group == null) return scanlator;
  if (ref.watch(pickedSourceProvider(mangaId)) == null) {
    return group.member(chapter.mangaId)?.sourceName ?? scanlator;
  }
  final elsewhere = ref.watch(
    readElsewhereProvider(
      mangaId,
    ).select((elsewhere) => elsewhere.sources[chapter.id]),
  );
  return elsewhere == null
      ? scanlator
      : localText(context, 'Read in $elsewhere', 'Dibaca di $elsewhere');
}

enum _Choice { all, source, edit }

/// The chapter count, and for a combined series which source's chapters it
/// counts: a tap picks another.
class ChapterCountTitle extends ConsumerWidget {
  const ChapterCountTitle({
    super.key,
    required this.manga,
    required this.count,
    this.enabled = true,
    this.style,
  });

  final MangaDto manga;
  final int count;
  final bool enabled;
  final TextStyle? style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final total = Text(context.l10n.noOfChapters(count), style: style);
    final group = ref.watch(sourceGroupProvider(manga.id));
    if (group == null) return total;
    final picked = ref.watch(pickedSourceProvider(manga.id));
    final colors = context.theme.colorScheme;
    final allSources = localText(context, 'All sources', 'Semua source');
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: AppleGlassPopupButton<(_Choice, int?)>(
        tooltip: localText(context, 'Choose source', 'Pilih source'),
        enabled: enabled,
        initialValue: picked == null
            ? (_Choice.all, null)
            : (_Choice.source, picked.mangaId),
        borderRadius: BorderRadius.circular(8),
        position: PopupMenuPosition.under,
        constraints: const BoxConstraints(minWidth: 260, maxWidth: 320),
        popUpAnimationStyle: context.motionStyle,
        onSelected: (choice) => switch (choice) {
          (_Choice.edit, _) => openEditSources(
            context,
            group,
            title: manga.title,
          ),
          (_, final mangaId) =>
            ref.read(sourceViewProvider(group.id).notifier).show(mangaId),
        },
        itemBuilder: (context) => _items(context, ref, group, picked),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              total,
              const SizedBox(height: 2),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      picked?.sourceName ?? allSources,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    FluentIcons.chevron_down_16_regular,
                    size: 14,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<PopupMenuEntry<(_Choice, int?)>> _items(
    BuildContext context,
    WidgetRef ref,
    SourceGroup group,
    SourceMember? picked,
  ) {
    final known = ref.read(combinedChaptersProvider).value ?? const {};
    List<ChapterDto> chaptersOf(int mangaId) =>
        ref.read(mangaChapterListProvider(mangaId: mangaId)).value ??
        known[mangaId] ??
        const [];
    final chapters = {for (final id in group.mangaIds) id: chaptersOf(id)};
    final all = CombinedSeries(group, chapters);
    final language = group.main.language;
    final ours = [
      for (final member in group.members)
        if (sameSourceLanguage(language, member.language)) member,
    ];
    final others = [
      for (final member in group.members)
        if (!ours.contains(member)) member,
    ];
    String? unread(Iterable<ChapterDto> chapters) {
      final count = chapters.where((chapter) => !chapter.user.isRead).length;
      return count == 0 ? null : context.l10n.unreadCount(count);
    }

    PopupMenuEntry<(_Choice, int?)> source(SourceMember member) {
      final own = chapters[member.mangaId]!;
      return _item(
        context,
        value: (_Choice.source, member.mangaId),
        selected: picked == member,
        title: member.sourceName,
        details: [
          if (others.contains(member)) ?sourceLanguageName(member.language),
          if (own.isNotEmpty &&
              member.inAll == null &&
              ours.contains(member) &&
              !all.mixed.contains(member.mangaId))
            localText(context, "Numbers don't match", 'Nomor tidak cocok')
          else
            ?unread(own),
        ],
        count: own.length,
      );
    }

    return [
      _item(
        context,
        value: (_Choice.all, null),
        selected: picked == null,
        title: localText(context, 'All sources', 'Semua source'),
        details: [
          if (others.isNotEmpty) ?sourceLanguageName(language),
          ?unread(all.chapters.chapters),
        ],
        count: all.chapters.chapters.length,
      ),
      for (final member in ours) source(member),
      if (others.isNotEmpty) const PopupMenuDivider(),
      for (final member in others) source(member),
      const PopupMenuDivider(),
      PopupMenuItem(
        value: (_Choice.edit, null),
        child: Row(
          children: [
            const SizedBox(
              width: 32,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Icon(FluentIcons.edit_24_regular, size: 20),
              ),
            ),
            Text(localText(context, 'Edit sources', 'Edit source')),
          ],
        ),
      ),
    ];
  }

  PopupMenuEntry<(_Choice, int?)> _item(
    BuildContext context, {
    required (_Choice, int?) value,
    required bool selected,
    required String title,
    required List<String> details,
    required int count,
  }) {
    final colors = context.theme.colorScheme;
    return PopupMenuItem(
      value: value,
      height: details.isEmpty ? kMinInteractiveDimension : 58,
      child: Semantics(
        selected: selected,
        child: Row(
          children: [
            SizedBox(
              width: 32,
              child: selected
                  ? Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Icon(
                        FluentIcons.checkmark_24_regular,
                        size: 20,
                        color: colors.primary,
                      ),
                    )
                  : null,
            ),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: selected ? TextStyle(color: colors.primary) : null,
                  ),
                  if (details.isNotEmpty)
                    Text(
                      details.join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              '$count',
              style: context.textTheme.bodyLarge?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
