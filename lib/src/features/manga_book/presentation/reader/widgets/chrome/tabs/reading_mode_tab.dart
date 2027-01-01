// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../../constants/db_keys.dart';
import '../../../../../../../constants/enum.dart';
import '../../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../../widgets/panel/panel_rows.dart';
import '../../../../../../settings/presentation/reader/widgets/reader_auto_webtoon_mode/reader_auto_webtoon_mode.dart';
import '../../../../../../settings/presentation/reader/widgets/reader_mode_tile/reader_mode_tile.dart';
import '../../../../../../settings/presentation/reader/widgets/reader_navigation_layout_tile/reader_navigation_layout_tile.dart';
import '../../../../../../settings/presentation/reader/widgets/reader_tap_invert/reader_tap_invert.dart';
import '../../../../../domain/manga/manga_model.dart';
import '../../../../manga_details/controller/manga_details_controller.dart';
import '../../../controller/auto_webtoon.dart';
import '../../../controller/reader_mode_adapter.dart';
import '../../../controller/reader_settings_model.dart';
import '../../../utils/reader_mode_kind.dart';
import '../reader_panel_rows.dart';

/// The mode automatic webtoon detection picks for this series, or null when
/// it is off or the series is not a webtoon.
ReaderMode? sessionAutoMode(
  WidgetRef ref, {
  required ReaderSettingsState settings,
  required int mangaId,
  String? localSeriesId,
  ReaderFormatMetadata? localFormat,
}) {
  final manga = localSeriesId == null
      ? ref.watch(mangaWithIdProvider(mangaId: mangaId)).value
      : null;
  return sessionAutoReaderMode(
    enabled: ref.watch(autoWebtoonModeProvider).ifNull(true),
    seriesMode: settings.readerMode,
    genres: localFormat?.genres ?? manga?.genre,
    sourceName: localFormat?.sourceName ?? manga?.source?.name,
    appMode: ref.watch(readerModeKeyProvider)?.appWide,
    rightToLeft: manga?.readsRightToLeft,
  );
}

/// The mode the reader is showing for this series, auto webtoon detection
/// included, so app-wide viewer settings are edited for the right viewer.
ReaderMode sessionReaderMode(
  WidgetRef ref, {
  required ReaderSettingsState settings,
  required int mangaId,
  String? localSeriesId,
  ReaderFormatMetadata? localFormat,
}) =>
    sessionAutoMode(
      ref,
      settings: settings,
      mangaId: mangaId,
      localSeriesId: localSeriesId,
      localFormat: localFormat,
    ) ??
    (settings.readerMode == ReaderMode.defaultReader
        ? (ref.watch(readerModeKeyProvider)?.appWide ??
              ReaderMode.singleHorizontalRTL)
        : settings.readerMode);

class ReadingModeTab extends ConsumerWidget {
  const ReadingModeTab({
    super.key,
    required this.mangaId,
    this.localSeriesId,
    this.localFormat,
  });

  final int mangaId;
  final String? localSeriesId;
  final ReaderFormatMetadata? localFormat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Everything here is app-wide, the same preferences Settings edits.
    final settings = ref.watch(
      readerSettingsModelProvider(mangaId, localSeriesId: localSeriesId),
    );
    final model = ref.read(
      readerSettingsModelProvider(
        mangaId,
        localSeriesId: localSeriesId,
      ).notifier,
    );
    final resolvedMode = sessionReaderMode(
      ref,
      settings: settings,
      mangaId: mangaId,
      localSeriesId: localSeriesId,
      localFormat: localFormat,
    );
    final autoApplies =
        sessionAutoMode(
          ref,
          settings: settings,
          mangaId: mangaId,
          localSeriesId: localSeriesId,
          localFormat: localFormat,
        ) !=
        null;
    final isLongStrip = switch (resolvedMode) {
      ReaderMode.webtoon ||
      ReaderMode.continuousVertical ||
      ReaderMode.continuousHorizontalLTR ||
      ReaderMode.continuousHorizontalRTL => true,
      _ => false,
    };
    // Default has no chip here, so the mode it stands for (Webtoon) is lit.
    final storedChip = ReaderModeAdapter.toChip(
      (ref.watch(readerModeKeyProvider) ?? DBKeys.readerMode.initial).appWide,
    );
    final autoWebtoon = ref.watch(autoWebtoonModeProvider).ifNull(true);
    final resolvedNav = effectiveNavigationLayout(ref, mode: resolvedMode);
    // Tap zones and inversion are kept per viewer, exactly as in Settings.
    final longStripViewer = !isPagedReaderMode(resolvedMode);
    final tapZones =
        (longStripViewer
            ? ref.watch(longStripNavigationLayoutKeyProvider)
            : ref.watch(pagedNavigationLayoutKeyProvider)) ??
        ReaderNavigationLayout.defaultNavigation;
    final tapInvert =
        (longStripViewer
            ? ref.watch(longStripTapInvertKeyProvider)
            : ref.watch(pagedTapInvertKeyProvider)) ??
        TapInvert.none;

    return PanelScroll(
      children: [
        PanelHeading(context.l10n.general),
        PanelCard(
          children: [
            PanelMenuRow<ReadingModeChip?>(
              title: context.l10n.readerSectionReadingMode,
              // Default only meant "follow Settings"; the choice is now Settings itself.
              options: [
                for (final chip in ReadingModeChip.values)
                  if (chip != ReadingModeChip.defaultChip)
                    (chip, chip.toLocale(context)),
              ],
              value: storedChip,
              valueLabel: storedChip == null
                  ? context.l10n.readerModeChipLegacyContinuous
                  : storedChip.toLocale(context),
              onChanged: (chip) => model.setReaderMode(
                ReaderModeAdapter.fromChip(chip!),
                overrideAuto: autoApplies,
              ),
            ),
            // Auto mode still opens manhwa, manhua and webtoons as webtoons.
            PanelSwitchRow(
              title: context.l10n.autoWebtoonMode,
              subtitle: context.l10n.autoWebtoonModeSubtitle,
              value: autoWebtoon,
              onChanged: ref.read(autoWebtoonModeProvider.notifier).update,
            ),
            _MenuRow(
              title: context.l10n.readerSectionRotation,
              values: ReaderOrientation.values,
              labelOf: (orientation) => orientation.toLocale(context),
              value: settings.readerOrientation,
              onChanged: model.setReaderOrientation,
            ),
            _MenuRow(
              title: context.l10n.readerSectionTapZones,
              values: ReaderNavigationLayout.displayOrder,
              labelOf: (layout) => layout.toLocale(context),
              value: tapZones,
              onChanged: (layout) =>
                  model.setNavigationLayout(layout, longStrip: longStripViewer),
            ),
            if (resolvedNav != ReaderNavigationLayout.disabled)
              _MenuRow(
                title: context.l10n.readerSectionTapInvert,
                values: TapInvert.values,
                labelOf: (invert) => invert.toLocale(context),
                value: tapInvert,
                onChanged: (invert) =>
                    model.setTapInvert(invert, longStrip: longStripViewer),
              ),
            ReaderSidePaddingRow(
              longStrip: longStripViewer,
              landscape: context.isLandscape,
            ),
          ],
        ),
        PanelHeading(
          isLongStrip
              ? context.l10n.readerGroupWebtoonViewer
              : context.l10n.readerGroupPagerViewer,
        ),
        if (isLongStrip)
          _LongStripSection(mangaId: mangaId, localSeriesId: localSeriesId)
        else
          _PagedSection(mangaId: mangaId, localSeriesId: localSeriesId),
      ],
    );
  }
}

/// A [PanelMenuRow] over the values of an enum.
class _MenuRow<T> extends StatelessWidget {
  const _MenuRow({
    required this.title,
    required this.values,
    required this.labelOf,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final List<T> values;
  final String Function(T value) labelOf;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => PanelMenuRow<T>(
    title: title,
    options: [for (final value in values) (value, labelOf(value))],
    value: value,
    valueLabel: labelOf(value),
    onChanged: onChanged,
  );
}

class _PagedSection extends ConsumerWidget {
  const _PagedSection({required this.mangaId, this.localSeriesId});

  final int mangaId;
  final String? localSeriesId;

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
    return PanelCard(
      children: [
        _MenuRow(
          title: context.l10n.imageScaleType,
          values: ImageScaleType.values,
          labelOf: (scale) => scale.toLocale(context),
          value: settings.imageScaleType,
          onChanged: model.setImageScaleType,
        ),
        _MenuRow(
          title: context.l10n.pageLayout,
          values: PageLayout.values,
          labelOf: (layout) => layout.toLocale(context),
          value: settings.pageLayout,
          onChanged: model.setPageLayout,
        ),
        _MenuRow(
          title: context.l10n.centerMarginType,
          values: CenterMarginType.values,
          labelOf: (margin) => margin.toLocale(context),
          value: settings.centerMarginType,
          onChanged: model.setCenterMarginType,
        ),
        PanelSliderRow(
          title: context.l10n.autoAdvanceInterval,
          value: settings.autoAdvanceIntervalSeconds.toDouble(),
          min: 1,
          max: 30,
          divisions: 29,
          labelOf: (value) => context.l10n.autoScrollSeconds(value.round()),
          onChanged: (value) =>
              model.setAutoAdvanceIntervalSeconds(value.round()),
        ),
        PanelSwitchRow(
          title: context.l10n.smallerTapZones,
          value: settings.smallerTapZones,
          onChanged: model.setSmallerTapZones,
        ),
        PanelSwitchRow(
          title: context.l10n.cropBorders,
          value: settings.cropBorders,
          onChanged: model.setCropBorders,
        ),
        PanelSwitchRow(
          title: context.l10n.splitWidePages,
          value: settings.dualPageSplitPaged,
          onChanged: model.setDualPageSplitPaged,
        ),
        if (settings.dualPageSplitPaged)
          PanelSwitchRow(
            title: context.l10n.invertSplitPagesPlacement,
            value: settings.dualPageInvertPaged,
            onChanged: model.setDualPageInvertPaged,
          ),
        PanelSwitchRow(
          title: context.l10n.rotateWidePagesToFit,
          value: settings.rotateWidePages,
          onChanged: model.setRotateWidePages,
        ),
        if (settings.rotateWidePages)
          PanelSwitchRow(
            title: context.l10n.invertWidePageRotation,
            value: settings.rotateWideInvert,
            onChanged: model.setRotateWideInvert,
          ),
        PanelSwitchRow(
          title: context.l10n.animatePageTransitions,
          value: settings.animatePageTransitions,
          onChanged: model.setAnimatePageTransitions,
        ),
        PanelSwitchRow(
          title: context.l10n.invertDoublePages,
          value: settings.invertDoublePages,
          onChanged: model.setInvertDoublePages,
        ),
        PanelSwitchRow(
          title: context.l10n.offsetDoublePages,
          value: settings.offsetDoublePages,
          onChanged: model.setOffsetDoublePages,
        ),
        PanelSwitchRow(
          title: context.l10n.dualPageSpreadInLandscape,
          value: settings.trueDualPageSpread,
          onChanged: model.setTrueDualPageSpread,
        ),
        PanelSwitchRow(
          title: context.l10n.doubleTapToZoom,
          value: settings.pagedDoubleTapToZoom,
          onChanged: model.setPagedDoubleTapToZoom,
        ),
        PanelSwitchRow(
          title: context.l10n.pinchToZoom,
          value: settings.pagedPinchToZoom,
          onChanged: model.setPagedPinchToZoom,
        ),
        PanelSwitchRow(
          title: context.l10n.disableZoomIn,
          value: settings.disableZoomIn,
          onChanged: model.setDisableZoomIn,
        ),
        PanelSwitchRow(
          title: context.l10n.disableZoomOut,
          value: settings.pagedDisableZoomOut,
          onChanged: model.setPagedDisableZoomOut,
        ),
        PanelSwitchRow(
          title: context.l10n.navigateToPan,
          value: settings.navigateToPan,
          onChanged: model.setNavigateToPan,
        ),
      ],
    );
  }
}

class _LongStripSection extends ConsumerWidget {
  const _LongStripSection({required this.mangaId, this.localSeriesId});

  final int mangaId;
  final String? localSeriesId;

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
    return PanelCard(
      children: [
        _MenuRow(
          title: context.l10n.webtoonScaleType,
          values: WebtoonScaleType.values,
          labelOf: (scale) => scale.toLocale(context),
          value: settings.webtoonScaleType,
          onChanged: model.setWebtoonScaleType,
        ),
        // Original size never widens a page, so there is nothing to limit.
        _WidthLimitRow(
          enabled: settings.webtoonScaleType != WebtoonScaleType.originalSize,
          usePixels: settings.longStripWidthLimitUsePixels,
          percent: settings.longStripWidthLimitPercent,
          px: settings.longStripWidthLimitPx,
          onUnitChanged: model.setLongStripWidthLimitUsePixels,
          onPercentCommitted: model.setLongStripWidthLimitPercent,
          onPxCommitted: model.setLongStripWidthLimitPx,
        ),
        PanelSwitchRow(
          title: context.l10n.smallerTapZones,
          value: settings.smallerTapZones,
          onChanged: model.setSmallerTapZones,
        ),
        PanelSwitchRow(
          title: context.l10n.cropBorders,
          value: settings.cropBordersWebtoon,
          onChanged: model.setCropBordersWebtoon,
        ),
        PanelSwitchRow(
          title: context.l10n.smoothAutoScroll,
          value: settings.smoothAutoScroll,
          onChanged: model.setSmoothAutoScroll,
        ),
        PanelSliderRow(
          title: context.l10n.autoScrollInterval,
          value: settings.autoScrollIntervalSeconds.toDouble(),
          min: 1,
          max: 30,
          divisions: 29,
          labelOf: (value) => context.l10n.autoScrollSeconds(value.round()),
          onChanged: (value) =>
              model.setAutoScrollIntervalSeconds(value.round()),
        ),
        _MenuRow(
          title: context.l10n.scrollAmount,
          values: ReaderScrollAmount.values,
          labelOf: (amount) => amount.toLocale(context),
          value: settings.readerScrollAmount,
          onChanged: model.setReaderScrollAmount,
        ),
        PanelSwitchRow(
          title: context.l10n.animatePageTransitions,
          value: settings.animatePageTransitions,
          onChanged: model.setAnimatePageTransitions,
        ),
        PanelSwitchRow(
          title: context.l10n.doubleTapToZoom,
          value: settings.longStripDoubleTapToZoom,
          onChanged: model.setLongStripDoubleTapToZoom,
        ),
        PanelSwitchRow(
          title: context.l10n.pinchToZoom,
          value: settings.longStripPinchToZoom,
          onChanged: model.setLongStripPinchToZoom,
        ),
        PanelSwitchRow(
          title: context.l10n.disableZoomOut,
          value: settings.longStripDisableZoomOut,
          onChanged: model.setLongStripDisableZoomOut,
        ),
      ],
    );
  }
}

/// How wide a long strip may get, in % of the screen or in pixels. The strip
/// is laid out again only once the slider is let go.
class _WidthLimitRow extends HookWidget {
  const _WidthLimitRow({
    required this.enabled,
    required this.usePixels,
    required this.percent,
    required this.px,
    required this.onUnitChanged,
    required this.onPercentCommitted,
    required this.onPxCommitted,
  });

  final bool enabled;
  final bool usePixels;
  final int percent;
  final int px;
  final ValueChanged<bool> onUnitChanged;
  final ValueChanged<int> onPercentCommitted;
  final ValueChanged<int> onPxCommitted;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final drag = useState<double?>(null);
    useEffect(() {
      drag.value = null;
      return null;
    }, [usePixels, enabled]);
    // Older saved values may lie outside the slider or between its steps.
    final saved = usePixels
        ? ((px.clamp(200, 2000) - 200) / 50).round() * 50 + 200
        : percent.clamp(10, 100);
    final rows = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelSegmentRow<bool>(
          title: l10n.longStripWidthLimit,
          options: [
            (false, l10n.longStripWidthLimitUnitPercent),
            (true, l10n.longStripWidthLimitUnitPixels),
          ],
          value: usePixels,
          onChanged: onUnitChanged,
        ),
        PanelSliderRow(
          semanticLabel: l10n.longStripWidthLimit,
          value: drag.value ?? saved.toDouble(),
          min: usePixels ? 200 : 10,
          max: usePixels ? 2000 : 100,
          divisions: usePixels ? 36 : 90,
          labelOf: (value) => usePixels
              ? l10n.longStripWidthLimitPx(value.round())
              : value >= 100
              ? l10n.longStripWidthLimitFullWidth
              : l10n.longStripWidthLimitPercent(value.round()),
          onChanged: enabled ? (value) => drag.value = value : null,
          onChangeEnd: (value) {
            (usePixels ? onPxCommitted : onPercentCommitted)(value.round());
            drag.value = null;
          },
        ),
      ],
    );
    return enabled
        ? rows
        : Semantics(
            enabled: false,
            child: IgnorePointer(child: Opacity(opacity: .38, child: rows)),
          );
  }
}
