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
import '../../../../utils/motion/reduce_motion.dart';
import '../../../../widgets/ios/apple_glass_popup_button.dart';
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
    this.chapterList,
    this.seriesUrl,
    this.showCount = true,
  });

  final ValueNotifier<Map<int, ChapterDto>> selectedChapters;
  final AsyncCallback afterOptionSelected;
  final List<ChapterDto>? chapterList;
  final String? seriesUrl;

  /// False where the bar on top counts and closes the selection.
  final bool showCount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canDownload = ref
        .watch(settledAccountAccessProvider)
        .allows(Enum$UserPermission.DOWNLOAD_CHAPTERS);
    Future<void> refresh([bool triggerAfterOption = true]) async {
      selectedChapters.value = {};
      if (triggerAfterOption) await afterOptionSelected();
    }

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
      refresh: refresh,
    );

    return SelectionActionBar(
      clearsSystemNav: true,
      leading: [
        if (showCount) ...[
          IconButton(
            tooltip: context.l10n.clearSelection,
            icon: const Icon(FluentIcons.dismiss_24_regular),
            onPressed: () => refresh(false),
          ),
          Text(
            '${selected.length}',
            style: context.textTheme.titleMedium,
            semanticsLabel: context.l10n.numSelected(selected.length),
          ),
        ],
      ],
      actions: [
        if (chapterList case final all?)
          IconButton(
            tooltip: context.l10n.selectAll,
            icon: const Icon(FluentIcons.select_all_on_24_regular),
            onPressed: () =>
                selectedChapters.value = {for (final c in all) c.id: c},
          ),
        IconButton(
          tooltip: allBookmarked
              ? context.l10n.removeBookmark
              : context.l10n.bookmark,
          icon: Icon(
            allBookmarked
                ? FluentIcons.bookmark_24_filled
                : FluentIcons.bookmark_24_regular,
          ),
          onPressed: none
              ? null
              : () => setChaptersBookmark(
                  ref: ref,
                  chapters: selected,
                  isBookmarked: !allBookmarked,
                  refresh: refresh,
                ),
        ),
        if (chapterList case final all?)
          IconButton(
            tooltip: context.l10n.markPreviousAsRead,
            icon: const Icon(FluentIcons.text_bullet_list_checkmark_20_regular),
            onPressed: none
                ? null
                : () => markPreviousAsRead(
                    context: context,
                    ref: ref,
                    bulkList: all,
                    anchor: selected.last,
                    refresh: refresh,
                  ),
          ),
        IconButton(
          tooltip: allRead
              ? context.l10n.markAsUnread
              : context.l10n.markAsRead,
          icon: Icon(
            allRead ? Icons.remove_done_rounded : Icons.done_all_rounded,
          ),
          onPressed: none
              ? null
              : () => markChaptersRead(
                  context: context,
                  ref: ref,
                  chapters: selected,
                  isRead: !allRead,
                  refresh: refresh,
                ),
        ),
        IconButton(
          tooltip: canDownload
              ? context.l10n.download
              : context.l10n.accountPermissionDenied,
          icon: const Icon(FluentIcons.cloud_arrow_down_24_regular),
          onPressed: none || !canDownload
              ? null
              : () => queueServerDownload(
                  context: context,
                  ref: ref,
                  chapterIds: selectedChapters.value.keys.toList(),
                  refresh: refresh,
                ),
        ),
        if (more.isNotEmpty)
          AppleGlassPopupButton<void>(
            tooltip: context.l10n.more,
            icon: const Icon(FluentIcons.more_vertical_24_regular),
            itemBuilder: (_) => more,
            popUpAnimationStyle: context.motionStyle,
          ),
      ],
    );
  }
}
