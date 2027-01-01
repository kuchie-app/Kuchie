// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../graphql/__generated__/schema.graphql.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../widgets/ios/apple_glass_toolbar.dart';
import '../../../../widgets/selection_action_bar.dart';
import '../../../account/data/account_providers.dart';
import '../../domain/chapter/chapter_model.dart';
import '../../presentation/manga_details/widgets/chapter_context_menu.dart';
import 'chapter_bulk_actions.dart';

/// What to do with the chapters picked, on the bar the library uses too.
class MultiChaptersActionsBottomAppBar extends ConsumerWidget {
  const MultiChaptersActionsBottomAppBar({
    super.key,
    required this.selectedChapters,
    required this.afterOptionSelected,
    required this.onSelectAll,
    this.chapterList,
    this.seriesUrl,
  });

  final ValueNotifier<Map<int, ChapterDto>> selectedChapters;
  final AsyncCallback afterOptionSelected;
  final VoidCallback onSelectAll;

  /// The series' chapters, to mark those before a chapter as read.
  final List<ChapterDto>? chapterList;
  final String? seriesUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canDownload = ref
        .watch(settledAccountAccessProvider)
        .allows(Enum$UserPermission.DOWNLOAD_CHAPTERS);
    void clear() => selectedChapters.value = {};
    // The selection is gone by then; one made since stays.
    Future<void> reload(bool _) => afterOptionSelected();

    final selected = selectedChapters.value.values.toList();
    final none = selected.isEmpty;
    final allBookmarked =
        !none && selected.every((c) => c.user.isBookmarked.ifNull());
    final allRead = !none && selected.every((c) => c.user.isRead.ifNull());
    final more = chapterSelectionMoreItems(
      context,
      ref,
      chapters: selected,
      seriesUrl: seriesUrl,
      refresh: afterOptionSelected,
      onShown: clear,
    );

    return SelectionActionBar(
      count: selected.length,
      onClear: clear,
      onSelectAll: onSelectAll,
      actions: [
        AppleGlassToolbarAction(
          id: 'selection-bookmark',
          symbol: allBookmarked ? 'bookmark.fill' : 'bookmark',
          label: allBookmarked
              ? context.l10n.removeBookmark
              : context.l10n.bookmark,
          fallbackIcon: allBookmarked
              ? FluentIcons.bookmark_24_filled
              : FluentIcons.bookmark_24_regular,
          onPressed: none
              ? null
              : () => setChaptersBookmark(
                  ref: ref,
                  chapters: selected,
                  isBookmarked: !allBookmarked,
                  refresh: reload,
                  onShown: clear,
                ),
        ),
        if (chapterList case final all?)
          AppleGlassToolbarAction(
            id: 'selection-read-previous',
            symbol: 'text.badge.checkmark',
            label: context.l10n.markPreviousAsRead,
            fallbackIcon: FluentIcons.text_bullet_list_checkmark_20_regular,
            onPressed: none
                ? null
                : () => markPreviousAsRead(
                    context: context,
                    ref: ref,
                    bulkList: all,
                    anchor: selected.last,
                    refresh: reload,
                    onShown: clear,
                  ),
          ),
        AppleGlassToolbarAction(
          id: 'selection-read',
          symbol: allRead ? 'checkmark.circle.badge.xmark' : 'checkmark.circle',
          label: allRead ? context.l10n.markAsUnread : context.l10n.markAsRead,
          fallbackIcon: allRead
              ? Icons.remove_done_rounded
              : Icons.done_all_rounded,
          onPressed: none
              ? null
              : () => markChaptersRead(
                  context: context,
                  ref: ref,
                  chapters: selected,
                  isRead: !allRead,
                  refresh: reload,
                  onShown: clear,
                ),
        ),
        AppleGlassToolbarAction(
          id: 'selection-download',
          symbol: 'arrow.down.circle',
          label: canDownload
              ? context.l10n.download
              : context.l10n.accountPermissionDenied,
          fallbackIcon: FluentIcons.cloud_arrow_down_24_regular,
          onPressed: none || !canDownload || areImportedFiles(ref, selected)
              ? null
              : () => queueServerDownload(
                  context: context,
                  ref: ref,
                  chapterIds: selectedChapters.value.keys.toList(),
                  refresh: reload,
                  onShown: clear,
                ),
        ),
        if (more.isNotEmpty)
          AppleGlassToolbarAction(
            id: 'selection-more',
            symbol: 'ellipsis',
            label: context.l10n.more,
            fallbackIcon: FluentIcons.more_vertical_24_regular,
            onPressed: null,
            popup: (_) => more,
          ),
      ],
    );
  }
}
