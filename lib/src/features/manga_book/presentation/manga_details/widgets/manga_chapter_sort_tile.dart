// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../constants/enum.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/misc/toast/toast.dart';
import '../../../../../widgets/panel/panel_rows.dart';
import '../controller/manga_details_controller.dart';

class MangaChapterSortTile extends ConsumerWidget {
  const MangaChapterSortTile({
    super.key,
    required this.mangaId,
    required this.sortType,
  });
  final int mangaId;
  final ChapterSort sortType;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sortedBy = ref.watch(
      mangaChapterSortPreferenceProvider(mangaId: mangaId),
    );
    final sortedDirection = ref.watch(
      mangaChapterSortDirectionPreferenceProvider(mangaId: mangaId),
    );
    void showError(AsyncValue<void> result) {
      if (context.mounted) result.showToastOnError(ref.read(toastProvider));
    }

    final chosen = sortType == sortedBy;
    final ascending = sortedDirection.ifNull(true);
    return PanelCheckRow(
      title: sortType.toLocale(context),
      chosen: chosen,
      mark: ascending
          ? FluentIcons.arrow_up_20_regular
          : FluentIcons.arrow_down_20_regular,
      markLabel: ascending
          ? context.l10n.opdsSortAscending
          : context.l10n.opdsSortDescending,
      onTap: () =>
          (chosen
                  ? ref
                        .read(
                          mangaChapterSortDirectionPreferenceProvider(
                            mangaId: mangaId,
                          ).notifier,
                        )
                        .update(!ascending)
                  : ref
                        .read(
                          mangaChapterSortPreferenceProvider(
                            mangaId: mangaId,
                          ).notifier,
                        )
                        .update(sortType))
              .then(showError),
    );
  }
}
