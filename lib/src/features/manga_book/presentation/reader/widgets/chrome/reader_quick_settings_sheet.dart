import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/db_keys.dart';
import '../../../../../../constants/enum.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../widgets/app_bottom_sheet.dart';
import '../../../../../../widgets/panel/panel_rows.dart';
import '../../../../../settings/presentation/reader/widgets/reader_general_prefs/reader_general_prefs.dart';
import '../../../../../settings/presentation/reader/widgets/reader_mode_tile/reader_mode_tile.dart';
import '../../../../../settings/presentation/reader/widgets/reader_navigation_layout_tile/reader_navigation_layout_tile.dart';
import '../../../../../settings/presentation/reader/widgets/reader_tap_zones/reader_tap_zones_editor.dart';
import '../../../../../settings/presentation/reader/widgets/reader_webtoon_prefs/reader_webtoon_prefs.dart';
import '../../../../../settings/widgets/settings_group_card/settings_group_card.dart';
import '../../controller/auto_scroll_controller.dart';
import '../../controller/auto_webtoon.dart';
import '../../controller/reader_settings_model.dart';
import '../../sharpen/page_sharpness_line.dart';
import '../../utils/reader_mode_kind.dart';
import 'reader_panel_rows.dart';
import 'reader_settings_dialog.dart';
import 'tabs/reading_mode_tab.dart';

/// The reader's settings, kept short like Tachimanga: reading mode,
/// rotation, tap zones, background, side padding, crop borders, sharpen and
/// auto scroll, with every other option one tap away under Advanced. Server and
/// on-device series open the same sheet; [localSeriesId] picks the storage.
/// [page] is the address of the page on screen.
/// What is changed most while reading. The bars make way and the page keeps
/// its colours, so a change shows on it at once.
Future<void> showReaderQuickSettings({
  required BuildContext context,
  required WidgetRef ref,
  required int mangaId,
  String? localSeriesId,
  ReaderFormatMetadata? localFormat,
  required ValueNotifier<bool> visibility,
  String? page,
  ValueChanged<bool>? onKoReaderSync,
}) {
  final wasVisible = visibility.value;
  visibility.value = false;
  var advanced = false;
  return showAppBottomSheet<void>(
    context: context,
    barrierColor: Colors.transparent,
    toBottomEdge: true,
    builder: (sheet) => _ReaderQuickSettings(
      mangaId: mangaId,
      localSeriesId: localSeriesId,
      localFormat: localFormat,
      page: page,
      onAdvanced: () {
        advanced = true;
        Navigator.pop(sheet);
        unawaited(
          showReaderSettingsSheet(
            context: context,
            ref: ref,
            mangaId: mangaId,
            localSeriesId: localSeriesId,
            localFormat: localFormat,
            visibility: visibility,
            barsVisible: wasVisible,
            onKoReaderSync: onKoReaderSync,
          ),
        );
      },
    ),
  ).whenComplete(() {
    if (!advanced && context.mounted) visibility.value = wasVisible;
  });
}

class _ReaderQuickSettings extends ConsumerWidget {
  const _ReaderQuickSettings({
    required this.mangaId,
    required this.localSeriesId,
    required this.localFormat,
    required this.page,
    required this.onAdvanced,
  });

  final int mangaId;
  final String? localSeriesId;
  final ReaderFormatMetadata? localFormat;
  final String? page;
  final VoidCallback onAdvanced;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = readerSettingsModelProvider(
      mangaId,
      localSeriesId: localSeriesId,
    );
    final settings = ref.watch(provider);
    final model = ref.read(provider.notifier);
    final autoScroll = ref.watch(autoScrollActiveProvider);
    final l10n = context.l10n;
    final globalMode =
        (ref.watch(readerModeKeyProvider) ?? DBKeys.readerMode.initial).appWide;
    final autoApplies =
        sessionAutoMode(
          ref,
          settings: settings,
          mangaId: mangaId,
          localSeriesId: localSeriesId,
          localFormat: localFormat,
        ) !=
        null;
    // Viewer settings are saved per viewer, so edit the one this series shows.
    final longStripViewer = !isPagedReaderMode(
      sessionReaderMode(
        ref,
        settings: settings,
        mangaId: mangaId,
        localSeriesId: localSeriesId,
        localFormat: localFormat,
      ),
    );
    final paged = !longStripViewer;
    final cropBorders = paged
        ? settings.cropBorders
        : settings.cropBordersWebtoon;
    final sharpen =
        ref.watch(pageSharpenKeyProvider) ?? DBKeys.pageSharpen.initial;
    final tapZones =
        (longStripViewer
            ? ref.watch(longStripNavigationLayoutKeyProvider)
            : ref.watch(pagedNavigationLayoutKeyProvider)) ??
        ReaderNavigationLayout.defaultNavigation;

    // Scroll and page advance share the switch but keep their own speed.
    final interval = paged
        ? ref.watch(autoAdvanceIntervalSecondsProvider) ??
              DBKeys.autoAdvanceIntervalSeconds.initial
        : ref.watch(autoScrollIntervalSecondsProvider) ??
              DBKeys.autoScrollIntervalSeconds.initial;
    void setInterval(int value) {
      final clamped = value.clamp(1, 30);
      if (paged) {
        ref.read(autoAdvanceIntervalSecondsProvider.notifier).update(clamped);
      } else {
        ref.read(autoScrollIntervalSecondsProvider.notifier).update(clamped);
      }
    }

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: context.height * (context.isLandscape ? .88 : .72),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppSheetHeader(title: l10n.migrateReaderSettings),
          Flexible(
            child: PanelScroll(
              topPadding: 4,
              children: [
                PanelCard(
                  children: [
                    PanelMenuRow<ReaderMode>(
                      icon: FluentIcons.phone_24_regular,
                      title: l10n.readerMode,
                      // Saved app-wide, like Settings; Default would mean itself.
                      options: [
                        for (final mode in ReaderMode.displayOrder.sublist(1))
                          (mode, mode.toLocale(context)),
                      ],
                      value: globalMode,
                      valueLabel: globalMode.toLocale(context),
                      onChanged: (mode) =>
                          model.setReaderMode(mode, overrideAuto: autoApplies),
                    ),
                    PanelMenuRow<ReaderOrientation>(
                      icon: FluentIcons.phone_update_24_regular,
                      title: l10n.readerSectionRotation,
                      options: [
                        for (final orientation in ReaderOrientation.values)
                          (orientation, orientation.toLocale(context)),
                      ],
                      value: settings.readerOrientation,
                      onChanged: model.setReaderOrientation,
                    ),
                    PanelRow(
                      icon: FluentIcons.tap_single_24_regular,
                      title: l10n.readerNavigationLayout,
                      value: tapZones.toLocale(context),
                      onTap: () => showAppBottomSheet<void>(
                        context: context,
                        toBottomEdge: true,
                        builder: (_) =>
                            ReaderTapZonesSheet(longStrip: longStripViewer),
                      ),
                    ),
                    ReaderBackgroundRow(
                      icon: FluentIcons.dark_theme_24_regular,
                      value: settings.backgroundColor,
                      onChanged: model.setBackgroundColor,
                    ),
                  ],
                ),
                PanelCard(
                  children: [
                    PanelSwitchRow(
                      icon: FluentIcons.crop_24_regular,
                      title: l10n.cropBorders,
                      value: cropBorders,
                      onChanged: paged
                          ? model.setCropBorders
                          : model.setCropBordersWebtoon,
                    ),
                    if (!kIsWeb)
                      PanelMenuRow<PageSharpen>(
                        icon: FluentIcons.image_sparkle_24_regular,
                        title: l10n.pageSharpen,
                        header: PanelMenuHeader(PageSharpnessLine(page: page)),
                        options: [
                          for (final level in PageSharpen.choices)
                            (level, level.toLocale(context)),
                        ],
                        value: sharpen,
                        onChanged: ref
                            .read(pageSharpenKeyProvider.notifier)
                            .update,
                      ),
                    ReaderSidePaddingRow(
                      icon: FluentIcons.auto_fit_width_24_regular,
                      longStrip: longStripViewer,
                      landscape: context.isLandscape,
                    ),
                  ],
                ),
                PanelCard(
                  children: [
                    PanelSwitchRow(
                      icon: FluentIcons.play_circle_24_regular,
                      title: paged ? l10n.autoAdvance : l10n.autoScroll,
                      value: autoScroll,
                      onChanged: (_) =>
                          ref.read(autoScrollActiveProvider.notifier).toggle(),
                    ),
                    if (autoScroll)
                      PanelStepperRow(
                        icon: FluentIcons.timer_24_regular,
                        title: l10n.autoScrollInterval,
                        value: interval,
                        min: 1,
                        max: 30,
                        labelOf: l10n.autoScrollSeconds,
                        onChanged: setInterval,
                      ),
                    PanelRow(
                      icon: FluentIcons.options_24_regular,
                      title: l10n.advanced,
                      trailing: const SettingsChevron(),
                      onTap: onAdvanced,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
