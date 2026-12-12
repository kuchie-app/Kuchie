// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/misc/language_flag.dart';
import '../../../../../utils/misc/toast/toast.dart';
import '../../../../../widgets/app_bottom_sheet.dart';
import '../../../../../widgets/lifted_reorder_proxy.dart';
import '../../../../../widgets/manga_cover/grid/manga_cover_grid_tile.dart';
import '../../../../local_collection/data/local_library_bridge.dart';
import '../../../../local_collection/presentation/local_ui.dart';
import '../../../../manga_book/domain/chapter/merged_chapters.dart';
import '../../../../manga_book/domain/manga/manga_model.dart';
import '../../../../manga_book/domain/manga/source_group.dart';
import '../controller/source_groups.dart';

/// The name of a source's language, null for one without its own.
String? sourceLanguageName(String language) =>
    namesLanguage(language) ? languageDisplayName(language) : null;

/// Asks in which order [series] become one entry, then combines them. Series
/// already combined bring their other sources along. True once combined.
Future<bool> combineSources(BuildContext context, List<MangaDto> series) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final groups = container.read(sourceGroupsProvider);
  final ids = combinedLinks([for (final manga in series) manga.id], groups);
  if (ids.length < 2) return false;
  return _open(context, ids.keys.toList(), editing: false);
}

/// Asks how [manga], not in the library yet, joins [existing]. The links to
/// save once it was added, or null when cancelled.
Future<Map<int, SourceLink?>?> pickSourceLinks(
  BuildContext context, {
  required List<MangaDto> existing,
  required MangaDto manga,
  required Map<int, SourceGroup> groups,
}) => showAppBottomSheet<Map<int, SourceLink?>>(
  context: context,
  builder: (_) => SourcesSheet(
    mangaIds: combinedLinks([
      for (final manga in existing) manga.id,
      manga.id,
    ], groups).keys.toList(),
    groups: groups,
    editing: false,
    added: manga,
  ),
);

/// The texts saving links needs, read before a page may close.
typedef SourceLinkTexts = ({String message, String undo, String failed});

SourceLinkTexts sourcesCombinedTexts(BuildContext context) => (
  message: localText(context, 'Sources combined', 'Source digabung'),
  undo: context.l10n.undo,
  failed: context.l10n.errorSomethingWentWrong,
);

/// Changes the order of [group], what "All sources" shows of it, or takes a
/// source out again.
Future<bool> editSources(
  BuildContext context,
  SourceGroup group, {
  VoidCallback? onAddSource,
}) => _open(
  context,
  group.mangaIds.toList(),
  editing: true,
  onAddSource: onAddSource,
);

Future<bool> _open(
  BuildContext context,
  List<int> mangaIds, {
  required bool editing,
  VoidCallback? onAddSource,
}) async {
  // The page that asked may be gone before the links are saved.
  final container = ProviderScope.containerOf(context, listen: false);
  final combined = sourcesCombinedTexts(context);
  final texts = editing
      ? (
          message: localText(context, 'Sources changed', 'Source diubah'),
          undo: combined.undo,
          failed: combined.failed,
        )
      : combined;
  final groups = container.read(sourceGroupsProvider);
  final links = await showAppBottomSheet<Map<int, SourceLink?>>(
    context: context,
    builder: (_) => SourcesSheet(
      mangaIds: mangaIds,
      groups: groups,
      editing: editing,
      onAddSource: onAddSource,
    ),
  );
  if (links == null) return false;
  final before = currentLinks(links.keys, groups);
  unawaited(saveSourceLinks(container, links, before: before, texts: texts));
  return true;
}

/// Saves [links] behind the screen that already shows them, with a way back
/// to [before].
Future<void> saveSourceLinks(
  ProviderContainer container,
  Map<int, SourceLink?> links, {
  required Map<int, SourceLink?> before,
  required SourceLinkTexts texts,
}) async {
  final changes = container.read(sourceLinkChangesProvider.notifier);
  final toast = container.read(toastProvider);
  final saving = changes.save(links);
  toast?.showWithAction(
    texts.message,
    actionLabel: texts.undo,
    // After the change itself, so both end up on the server in order.
    onAction: () => unawaited(
      saving.then((_) => changes.save(before)).then((saved) {
        if (!saved) toast.showError(texts.failed);
      }),
    ),
  );
  if (!await saving) toast?.showError(texts.failed);
}

class SourcesSheet extends HookConsumerWidget {
  const SourcesSheet({
    super.key,
    required this.mangaIds,
    required this.groups,
    required this.editing,
    this.added,
    this.onAddSource,
  });

  final List<int> mangaIds;
  final Map<int, SourceGroup> groups;
  final bool editing;

  /// A series about to be added to the library with these.
  final MangaDto? added;
  final VoidCallback? onAddSource;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final order = useState(mangaIds);
    final inAll = useState<Map<int, bool?>>({
      for (final id in mangaIds) id: groups[id]?.member(id)?.inAll,
    });
    final rows = {...ref.watch(librarySeriesProvider(mangaIds.join(',')))};
    if (added case final added?) rows[added.id] = added;
    final known =
        ref.watch(knownChaptersProvider(mangaIds.join(','))).value ?? const {};
    final covers = ref.watch(localLibraryActiveProvider)
        ? ref.watch(localLibraryCoversProvider)
        : null;
    final colors = context.theme.colorScheme;
    final muted = context.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );

    final links = {...combinedLinks(order.value, const {}, inAll: inAll.value)};
    final members = sourceGroupsOf(rows.values, changes: links);
    final group = members[order.value.first];
    final shown = group == null
        ? const <int>[]
        : sourcesInAll(group, {
            // A list not known yet counts as whatever the language says.
            for (final id in order.value) id: known[id] ?? const [],
          });
    bool mixed(SourceMember member) =>
        shown.contains(member.mangaId) ||
        (known[member.mangaId]?.isEmpty ?? true) &&
            (member == group!.main ||
                (member.inAll ??
                    sameSourceLanguage(group.main.language, member.language)));
    final total = shown.isEmpty
        ? 0
        : mergeChapters([
            for (final id in shown) (mangaId: id, chapters: known[id]!),
          ]).chapters.length;

    void remove(int id) {
      order.value = [...order.value]..remove(id);
    }

    void save() {
      final group = groups[mangaIds.first]?.id;
      Navigator.of(context).pop(<int, SourceLink?>{
        for (final id in mangaIds) id: null,
        if (order.value.length > 1)
          for (final MapEntry(key: id, value: link) in links.entries)
            // An edited group stays the same one.
            id: editing && group != null
                ? SourceLink(
                    group: group,
                    position: link!.position,
                    inAll: link.inAll,
                  )
                : link,
      });
    }

    // Said only where the sources differ in it.
    final languages =
        group != null &&
        group.members.any(
          (member) => !sameSourceLanguage(group.main.language, member.language),
        );

    String detail(SourceMember member) {
      final chapters = known[member.mangaId];
      final own = chapters != null && chapters.isNotEmpty;
      final differs =
          own &&
          member.inAll == null &&
          !mixed(member) &&
          sameSourceLanguage(group!.main.language, member.language);
      return [
        if (own) context.l10n.noOfChapters(chapters.length),
        if (languages) ?sourceLanguageName(member.language),
        if (differs)
          localText(context, "Numbers don't match", 'Nomor tidak cocok'),
      ].join(' · ');
    }

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSheetHeader(
            title: editing
                ? localText(context, 'Edit sources', 'Edit source')
                : localText(context, 'Combine sources', 'Gabungkan source'),
            showClose: false,
          ),
          if (group != null) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                localText(
                  context,
                  'The top source opens first. Others fill the gaps.',
                  'Source teratas dibuka dulu. Yang lain mengisi yang kurang.',
                ),
                style: context.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 12, 20, 4),
              child: Text(
                localText(context, 'Show in All', 'Tampil di Semua'),
                textAlign: TextAlign.end,
                style: muted,
              ),
            ),
            ReorderableListView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              proxyDecorator: liftedReorderProxy(
                color: colors.surfaceContainerHigh,
              ),
              onReorderItem: (from, to) {
                final next = [...order.value];
                next.insert(to, next.removeAt(from));
                order.value = next;
              },
              children: [
                for (final (index, member) in group.members.indexed)
                  _SourceRow(
                    key: ValueKey(member.mangaId),
                    index: index,
                    manga: rows[member.mangaId]!,
                    cover: covers?.of(member.mangaId),
                    name: member.sourceName,
                    detail: detail(member),
                    inAll: mixed(member),
                    // The first source is what the others add to.
                    onInAll: index == 0
                        ? null
                        : (value) => inAll.value = {
                            ...inAll.value,
                            member.mangaId: value,
                          },
                    onRemove: editing && group.members.length > 1
                        ? () => remove(member.mangaId)
                        : null,
                  ),
              ],
            ),
          ] else if (rows[order.value.first] case final manga?)
            // Everything but one was taken out: nothing is combined anymore.
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              title: Text(manga.source?.name ?? manga.title),
              subtitle: Text(
                localText(
                  context,
                  'Back to separate entries',
                  'Kembali jadi entri terpisah',
                ),
              ),
            ),
          if (onAddSource != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 10, top: 4),
                child: TextButton.icon(
                  icon: const Icon(FluentIcons.add_24_regular, size: 20),
                  label: Text(
                    localText(context, 'Add source', 'Tambah source'),
                  ),
                  onPressed: () {
                    Navigator.of(context).pop();
                    onAddSource!();
                  },
                ),
              ),
            ),
          if (total > 0 && group != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Text(
                localText(
                  context,
                  '${context.l10n.noOfChapters(total)} in All',
                  '${context.l10n.noOfChapters(total)} di Semua',
                ),
                style: context.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: rows.isEmpty ? null : save,
              child: Text(
                editing
                    ? context.l10n.save
                    : localText(context, 'Combine', 'Gabungkan'),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: () => Navigator.of(context).pop(),
              child: Text(context.l10n.cancel),
            ),
          ),
        ],
      ),
    );
  }
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({
    super.key,
    required this.index,
    required this.manga,
    required this.cover,
    required this.name,
    required this.detail,
    required this.inAll,
    required this.onInAll,
    required this.onRemove,
  });

  final int index;
  final MangaDto manga;
  final ImageProvider? cover;
  final String name;
  final String detail;
  final bool inAll;
  final ValueChanged<bool>? onInAll;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(8, 6, 16, 6),
      child: Row(
        children: [
          ReorderableDragStartListener(
            index: index,
            child: Semantics(
              label: localText(context, 'Move', 'Pindahkan'),
              child: SizedBox.square(
                dimension: 44,
                child: Icon(
                  FluentIcons.re_order_24_regular,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          ),
          ExcludeSemantics(
            child: IgnorePointer(
              child: SizedBox(
                width: 42,
                height: 60,
                child: MangaCoverGridTile(
                  manga: manga,
                  coverImage: cover,
                  showBadges: false,
                  showTitle: false,
                  showDarkOverlay: false,
                  borderRadius: const BorderRadius.all(Radius.circular(6)),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.textTheme.titleMedium,
                ),
                if (detail.isNotEmpty)
                  Text(
                    detail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          if (onRemove != null)
            IconButton(
              tooltip: localText(context, 'Separate', 'Pisahkan'),
              icon: const Icon(FluentIcons.link_dismiss_24_regular),
              onPressed: onRemove,
            ),
          Semantics(
            label: localText(
              context,
              'Show $name in All',
              'Tampilkan $name di Semua',
            ),
            child: Switch(value: inAll, onChanged: onInAll),
          ),
        ],
      ),
    );
  }
}
