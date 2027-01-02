// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../../constants/enum.dart';
import '../../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../../widgets/panel/panel_rows.dart';
import '../../../../../../settings/presentation/koreader_sync/data/koreader_sync_repository.dart';
import '../../../../../../settings/presentation/reader/widgets/reader_auto_webtoon_mode/reader_auto_webtoon_mode.dart';
import '../../../../../../settings/presentation/reader/widgets/reader_force_horizontal_seekbar_tile/reader_force_horizontal_seekbar_tile.dart';
import '../../../../../../settings/presentation/reader/widgets/reader_general_prefs/reader_general_prefs.dart';
import '../../../../../../settings/presentation/reader/widgets/reader_keep_screen_on_tile/reader_keep_screen_on_tile.dart';
import '../../../../../../settings/presentation/reader/widgets/reader_left_handed_seekbar_tile/reader_left_handed_seekbar_tile.dart';
import '../../../controller/reader_settings_model.dart';
import '../../../utils/koreader_progress_actions.dart';
import '../reader_panel_rows.dart';

class GeneralTab extends ConsumerWidget {
  const GeneralTab({
    super.key,
    required this.mangaId,
    this.localSeriesId,
    this.onKoReaderSync,
  });

  final int mangaId;
  final String? localSeriesId;

  /// Pushes (true) or pulls (false) this chapter's KOReader progress; shown
  /// only while signed in to KOReader Sync.
  final ValueChanged<bool>? onKoReaderSync;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(
      readerSettingsModelProvider(mangaId, localSeriesId: localSeriesId),
    );
    final model = ref.read(
      readerSettingsModelProvider(
        mangaId,
        localSeriesId: localSeriesId,
      ).notifier,
    );
    final forceHorizontal = usesHorizontalReaderSeekbar(context, ref);
    final leftHanded = ref
        .watch(leftHandedVerticalSeekbarProvider)
        .ifNull(false);
    final keepScreenOn = ref.watch(keepScreenOnProvider).ifNull(false);
    final autoWebtoon = ref.watch(autoWebtoonModeProvider).ifNull(true);
    final koReaderSync = onKoReaderSync;
    final koReaderSignedIn =
        koReaderSync != null &&
        ref.watch(koSyncStatusProvider).value?.isLoggedIn == true &&
        koSyncOnline(ref);
    void runKoReaderSync(bool push) {
      Navigator.of(context).pop();
      koReaderSync?.call(push);
    }

    return PanelScroll(
      children: [
        PanelHeading(context.l10n.readerGroupDisplay),
        PanelCard(
          children: [
            ReaderBackgroundRow(
              value: settings.backgroundColor,
              onChanged: model.setBackgroundColor,
            ),
            PanelSwitchRow(
              title: context.l10n.showPageNumber,
              value: settings.showPageNumber,
              onChanged: model.setShowPageNumber,
            ),
            PanelSwitchRow(
              title: context.l10n.readerFullscreen,
              value: settings.readerFullscreen,
              onChanged: model.setReaderFullscreen,
            ),
            if (settings.readerFullscreen)
              PanelSwitchRow(
                title: context.l10n.showContentInCutoutArea,
                value: settings.drawUnderCutout,
                onChanged: model.setDrawUnderCutout,
              ),
            PanelSwitchRow(
              title: context.l10n.readerKeepScreenOn,
              value: keepScreenOn,
              onChanged: ref.read(keepScreenOnProvider.notifier).update,
            ),
          ],
        ),
        PanelHeading(context.l10n.readerGroupNavigation),
        PanelCard(
          children: [
            PanelSwitchRow(
              title: context.l10n.forceHorizontalSeekbar,
              value: forceHorizontal,
              onChanged: ref
                  .read(forceHorizontalSeekbarProvider.notifier)
                  .update,
            ),
            if (!forceHorizontal) ...[
              PanelSwitchRow(
                title: context.l10n.showVerticalSeekbarInLandscape,
                value: settings.landscapeVerticalSeekbar,
                onChanged: model.setLandscapeVerticalSeekbar,
              ),
              PanelSwitchRow(
                title: context.l10n.leftHandedVerticalSeekbar,
                value: leftHanded,
                onChanged: ref
                    .read(leftHandedVerticalSeekbarProvider.notifier)
                    .update,
              ),
            ],
            PanelSwitchRow(
              title: context.l10n.showActionsOnLongTap,
              value: settings.readWithLongTap,
              onChanged: model.setReadWithLongTap,
            ),
            PanelSwitchRow(
              title: context.l10n.alwaysShowChapterTransition,
              value: settings.alwaysShowChapterTransition,
              onChanged: model.setAlwaysShowChapterTransition,
            ),
            if (localSeriesId == null)
              PanelSwitchRow(
                title: context.l10n.autoWebtoonMode,
                subtitle: context.l10n.autoWebtoonModeSubtitle,
                value: autoWebtoon,
                onChanged: ref.read(autoWebtoonModeProvider.notifier).update,
              ),
          ],
        ),
        PanelHeading(context.l10n.readerGroupEInk),
        PanelCard(
          children: [
            PanelSwitchRow(
              title: context.l10n.flashOnPageChange,
              value: settings.flashOnPageChange,
              onChanged: model.setFlashOnPageChange,
            ),
            if (settings.flashOnPageChange) ...[
              PanelSliderRow(
                title: context.l10n.flashDuration,
                value: settings.flashDuration.toDouble(),
                min: 1,
                max: 15,
                divisions: 14,
                labelOf: (value) => context.l10n.flashDurationMs(
                  value.round() * kFlashMsPerTick,
                ),
                onChanged: (value) => model.setFlashDuration(value.round()),
              ),
              PanelSliderRow(
                title: context.l10n.flashEvery,
                value: settings.flashPageInterval.toDouble(),
                min: 1,
                max: 10,
                divisions: 9,
                labelOf: (value) => context.l10n.flashEveryPages(value.round()),
                onChanged: (value) => model.setFlashPageInterval(value.round()),
              ),
              PanelMenuRow<FlashColor>(
                title: context.l10n.flashWith,
                options: [
                  for (final color in FlashColor.values)
                    (color, color.toLocale(context)),
                ],
                value: settings.flashColor,
                onChanged: model.setFlashColor,
              ),
            ],
          ],
        ),
        if (koReaderSignedIn) ...[
          PanelHeading(context.l10n.koreaderSync),
          PanelCard(
            children: [
              PanelRow(
                icon: FluentIcons.cloud_arrow_up_24_regular,
                title: context.l10n.pushKoReaderProgress,
                onTap: () => runKoReaderSync(true),
              ),
              PanelRow(
                icon: FluentIcons.cloud_arrow_down_24_regular,
                title: context.l10n.pullKoReaderProgress,
                onTap: () => runKoReaderSync(false),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
