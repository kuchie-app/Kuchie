import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/db_keys.dart';
import '../../../../../../constants/enum.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../widgets/app_bottom_sheet.dart';
import '../../../../../../widgets/popup_widgets/app_dialog.dart';
import '../../../../../../widgets/popup_widgets/radio_list_popup.dart';
import '../../../../../settings/presentation/reader/widgets/reader_general_prefs/reader_general_prefs.dart';
import '../../../../../settings/presentation/reader/widgets/reader_mode_tile/reader_mode_tile.dart';
import '../../../../../settings/presentation/reader/widgets/reader_navigation_layout_tile/reader_navigation_layout_tile.dart';
import '../../../../../settings/presentation/reader/widgets/reader_padding_slider/reader_padding_slider.dart';
import '../../../../../settings/presentation/reader/widgets/reader_tap_zones/reader_tap_zones_editor.dart';
import '../../../../../settings/presentation/reader/widgets/reader_webtoon_prefs/reader_webtoon_prefs.dart';
import '../../../../../settings/widgets/settings_group_card/settings_group_card.dart';
import '../../controller/auto_scroll_controller.dart';
import '../../controller/auto_webtoon.dart';
import '../../controller/reader_settings_model.dart';
import '../../sharpen/page_sharpness_line.dart';
import '../../utils/reader_mode_kind.dart';
import 'reader_settings_dialog.dart';
import 'tabs/reading_mode_tab.dart';

/// The reader's settings, kept short like Tachimanga: reading mode,
/// rotation, tap zones, background, side padding, crop borders, sharpen and
/// auto scroll, with every other option one tap away under Advanced. Server and
/// on-device series open the same sheet; [localSeriesId] picks the storage.
/// [page] is the address of the page on screen.
Future<void> showReaderQuickSettings({
  required BuildContext context,
  required WidgetRef ref,
  required int mangaId,
  String? localSeriesId,
  ReaderFormatMetadata? localFormat,
  required ValueNotifier<bool> visibility,
  String? page,
  ValueChanged<bool>? onKoReaderSync,
}) => showAppBottomSheet<void>(
  context: context,
  builder: (sheet) => _ReaderQuickSettings(
    mangaId: mangaId,
    localSeriesId: localSeriesId,
    localFormat: localFormat,
    page: page,
    onAdvanced: () {
      Navigator.pop(sheet);
      unawaited(
        showReaderSettingsSheet(
          context: context,
          ref: ref,
          mangaId: mangaId,
          localSeriesId: localSeriesId,
          localFormat: localFormat,
          visibility: visibility,
          onKoReaderSync: onKoReaderSync,
        ),
      );
    },
  ),
);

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

    Future<void> pick<T>({
      required String title,
      required List<T> options,
      required T value,
      required String Function(T) label,
      required ValueChanged<T> onChanged,
      Widget? header,
    }) => showAppDialog<void>(
      context: context,
      builder: (dialog) => RadioListPopup<T>(
        title: title,
        header: header,
        optionList: options,
        value: value,
        getOptionTitle: label,
        onChange: (next) {
          Navigator.pop(dialog);
          onChanged(next);
        },
      ),
    );

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(FluentIcons.phone_24_regular),
              title: Text(l10n.readerMode),
              subtitle: Text(globalMode.toLocale(context)),
              onTap: () => pick<ReaderMode>(
                title: l10n.readerMode,
                // Saved app-wide, like Settings; Default would mean itself.
                options: ReaderMode.displayOrder.sublist(1),
                value: globalMode,
                label: (mode) => mode.toLocale(context),
                onChanged: (mode) =>
                    model.setReaderMode(mode, overrideAuto: autoApplies),
              ),
            ),
            ListTile(
              leading: const Icon(FluentIcons.phone_update_24_regular),
              title: Text(l10n.readerSectionRotation),
              subtitle: Text(settings.readerOrientation.toLocale(context)),
              onTap: () => pick<ReaderOrientation>(
                title: l10n.readerSectionRotation,
                options: ReaderOrientation.values,
                value: settings.readerOrientation,
                label: (orientation) => orientation.toLocale(context),
                onChanged: model.setReaderOrientation,
              ),
            ),
            ListTile(
              leading: const Icon(FluentIcons.tap_single_24_regular),
              title: Text(l10n.readerNavigationLayout),
              subtitle: Text(tapZones.toLocale(context)),
              onTap: () => showAppBottomSheet<void>(
                context: context,
                builder: (_) => ReaderTapZonesSheet(longStrip: longStripViewer),
              ),
            ),
            ListTile(
              leading: const Icon(FluentIcons.dark_theme_24_regular),
              title: Text(l10n.readerBackgroundColor),
              subtitle: Text(settings.backgroundColor.toLocale(context)),
              onTap: () => pick<ReaderBackgroundColor>(
                title: l10n.readerBackgroundColor,
                options: ReaderBackgroundColor.values,
                value: settings.backgroundColor,
                label: (color) => color.toLocale(context),
                onChanged: model.setBackgroundColor,
              ),
            ),
            ReaderSidePaddingSlider(
              showIcon: true,
              longStrip: longStripViewer,
              landscape: context.isLandscape,
            ),
            SwitchListTile(
              secondary: const Icon(FluentIcons.crop_24_regular),
              title: Text(l10n.cropBorders),
              value: cropBorders,
              onChanged: paged
                  ? model.setCropBorders
                  : model.setCropBordersWebtoon,
            ),
            if (!kIsWeb)
              ListTile(
                leading: const Icon(FluentIcons.image_sparkle_24_regular),
                title: Text(l10n.pageSharpen),
                subtitle: Text(sharpen.toLocale(context)),
                onTap: () => pick<PageSharpen>(
                  title: l10n.pageSharpen,
                  header: PageSharpnessLine(page: page),
                  options: PageSharpen.choices,
                  value: sharpen,
                  label: (level) => level.toLocale(context),
                  onChanged: ref.read(pageSharpenKeyProvider.notifier).update,
                ),
              ),
            SwitchListTile(
              secondary: const Icon(FluentIcons.play_circle_24_regular),
              title: Text(paged ? l10n.autoAdvance : l10n.autoScroll),
              value: autoScroll,
              onChanged: (_) =>
                  ref.read(autoScrollActiveProvider.notifier).toggle(),
            ),
            // Faster = shorter interval, so "-" lowers the seconds.
            ListTile(
              leading: const Icon(FluentIcons.timer_24_regular),
              title: Text(l10n.autoScrollInterval),
              subtitle: Text(l10n.autoScrollSeconds(interval)),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(FluentIcons.subtract_24_regular),
                    onPressed: interval > 1
                        ? () => setInterval(interval - 1)
                        : null,
                  ),
                  IconButton(
                    icon: const Icon(FluentIcons.add_24_regular),
                    onPressed: interval < 30
                        ? () => setInterval(interval + 1)
                        : null,
                  ),
                ],
              ),
            ),
            ListTile(
              leading: const Icon(FluentIcons.code_24_regular),
              title: Text(l10n.advanced),
              trailing: const RowChevron(),
              onTap: onAdvanced,
            ),
          ],
        ),
      ),
    );
  }
}
