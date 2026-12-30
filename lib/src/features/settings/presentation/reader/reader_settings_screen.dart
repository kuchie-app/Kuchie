// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:io';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/misc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../constants/db_keys.dart';
import '../../../../constants/enum.dart';
import '../../../../routes/router_config.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/platform/platform_runtime.dart';
import '../../../../utils/texture_limit.dart';
import '../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../../widgets/desktop/desktop_top_bar.dart';
import '../../../../widgets/ios/apple_glass_capability.dart';
import '../../../../widgets/ios/scroll_under_scaffold.dart';
import '../../../../widgets/settings_list_view.dart';
import '../../../../widgets/shell/detail_navigation_shell_screen.dart';
import '../../../local_collection/presentation/local_ui.dart';
import '../../../manga_book/presentation/reader/translation/page_translation_settings.dart';
import '../../../manga_book/presentation/reader/translation/page_translation_text.dart';
import '../../search/settings_search_registry.dart';
import '../../widgets/settings_group_card/settings_group_card.dart';
import '../more/more_split_view.dart';
import 'widgets/long_strip_width_limit_slider/long_strip_width_limit_slider.dart';
import 'widgets/reader_auto_webtoon_mode/reader_auto_webtoon_mode.dart';
import 'widgets/reader_force_horizontal_seekbar_tile/reader_force_horizontal_seekbar_tile.dart';
import 'widgets/reader_general_prefs/reader_general_prefs.dart';
import 'widgets/reader_ignore_safe_area_tile/reader_ignore_safe_area_tile.dart';
import 'widgets/reader_initial_overlay_tile/reader_initial_overlay_tile.dart';
import 'widgets/reader_keep_screen_on_tile/reader_keep_screen_on_tile.dart';
import 'widgets/reader_last_page_swipe_tile/reader_last_page_swipe_tile.dart';
import 'widgets/reader_left_handed_seekbar_tile/reader_left_handed_seekbar_tile.dart';
import 'widgets/reader_mode_tile/reader_mode_tile.dart';
import 'widgets/reader_mouse_scroll_speed_slider/reader_mouse_scroll_speed_slider.dart';
import 'widgets/reader_orientation/reader_orientation_tile.dart';
import 'widgets/reader_padding_slider/reader_side_padding_page.dart';
import 'widgets/reader_paged_prefs/reader_paged_prefs.dart';
import 'widgets/reader_pinch_to_zoom/reader_pinch_to_zoom.dart';
import 'widgets/reader_setting_tiles.dart';
import 'widgets/reader_swipe_toggle_tile/reader_swipe_chapter_toggle_tile.dart';
import 'widgets/reader_tap_zones/reader_tap_zones_page.dart';
import 'widgets/reader_toolbar/reader_toolbar_page.dart';
import 'widgets/reader_toolbar/reader_toolbar_prefs.dart';
import 'widgets/reader_translation/reader_translation_page.dart';
import 'widgets/reader_volume_tap_invert_tile/reader_volume_tap_invert_tile.dart';
import 'widgets/reader_volume_tap_tile/reader_volume_tap_tile.dart';
import 'widgets/reader_webtoon_prefs/reader_webtoon_prefs.dart';
import 'widgets/reader_zoom_toggles/reader_zoom_toggles.dart';

/// The pages under Reader settings.
enum ReaderSettingsSection {
  tapZones(FluentIcons.tap_single_24_regular),
  toolbar(FluentIcons.options_24_regular),
  sidePadding(FluentIcons.auto_fit_width_24_regular),
  paged(FluentIcons.book_open_24_regular),
  webtoon(FluentIcons.phone_24_regular),
  translation(FluentIcons.translate_24_regular),
  advanced(FluentIcons.settings_24_regular);

  const ReaderSettingsSection(this.icon);

  final IconData icon;

  /// iOS Settings' tile: a filled glyph on a colour.
  IconData get filledIcon => switch (this) {
    tapZones => FluentIcons.tap_single_24_filled,
    toolbar => FluentIcons.options_24_filled,
    sidePadding => FluentIcons.auto_fit_width_24_filled,
    paged => FluentIcons.book_open_24_filled,
    webtoon => FluentIcons.phone_24_filled,
    translation => FluentIcons.translate_24_filled,
    advanced => FluentIcons.settings_24_filled,
  };

  Color get tint => switch (this) {
    tapZones => SettingsTint.pink,
    toolbar => SettingsTint.blue,
    sidePadding => SettingsTint.green,
    paged => SettingsTint.orange,
    webtoon => SettingsTint.purple,
    translation => SettingsTint.mint,
    advanced => SettingsTint.darkGray,
  };

  String title(BuildContext context) => switch (this) {
    tapZones => context.l10n.readerSectionTapZones,
    toolbar => context.l10n.readerToolbar,
    sidePadding => context.l10n.sidePadding,
    paged => context.l10n.readerGroupPagerViewer,
    webtoon => context.l10n.readerGroupWebtoonViewer,
    translation => localText(context, 'Translation', 'Terjemahan'),
    advanced => context.l10n.advanced,
  };
}

class ReaderSettingsScreen extends ConsumerWidget {
  const ReaderSettingsScreen({super.key, this.section, this.highlight});

  /// Null is the Reader page itself; the others open from it.
  final ReaderSettingsSection? section;

  /// The setting a search result points at.
  final String? highlight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isVolumeTapEnabled = ref.watch(volumeTapProvider).ifNull();
    final forceHorizontal = usesHorizontalReaderSeekbar(context, ref);
    final fullscreen = ref.watch(readerFullscreenProvider).ifNull(true);
    final flash = ref.watch(flashOnPageChangeProvider).ifNull(false);
    final splitPaged = ref.watch(dualPageSplitPagedProvider).ifNull(false);
    final rotateWide = ref.watch(rotateWidePagesProvider).ifNull(false);
    final disableZoomIn = ref.watch(disableZoomInProvider).ifNull(false);
    final showVolumeKeys = !kIsWeb && isAndroidRuntime;
    final showNavigation = showVolumeKeys || isMouseWheelRuntime;

    T? enumOf<T>(ProviderListenable<T?> p) => ref.watch(p);
    void Function(T?) setEnum<T>(Refreshable<dynamic> notifier) =>
        (v) => (ref.read(notifier) as dynamic).update(v);

    final ios = settingsUseIOSGroups(context);
    List<Widget> mainPage() => [
      SettingsGroupCard(
        children: [
          const SettingsHighlightTarget(
            id: 'readerMode',
            child: ReaderModeTile(),
          ),
          SettingsHighlightTarget(
            id: 'autoWebtoonMode',
            child: ReaderBoolTile(
              title: context.l10n.autoWebtoonMode,
              subtitle: context.l10n.autoWebtoonModeSubtitle,
              value: ref.watch(autoWebtoonModeProvider).ifNull(true),
              onChanged: ref.read(autoWebtoonModeProvider.notifier).update,
            ),
          ),
          const SettingsHighlightTarget(
            id: 'readerRotation',
            child: ReaderOrientationTile(),
          ),
          if (!kIsWeb)
            SettingsHighlightTarget(
              id: 'pageSharpen',
              child: ReaderChoiceChips<PageSharpen>(
                label: context.l10n.pageSharpen,
                values: PageSharpen.choices,
                selected:
                    enumOf(pageSharpenKeyProvider) ??
                    DBKeys.pageSharpen.initial,
                labelOf: (v) => v.toLocale(context),
                onSelected: setEnum(pageSharpenKeyProvider.notifier),
              ),
            ),
        ],
      ),
      const SizedBox(height: 16),
      SettingsGroupCard(
        children: [
          for (final page in ReaderSettingsSection.values)
            // Page translation runs on Apple's on-device frameworks.
            if (page != ReaderSettingsSection.translation ||
                translationOnThisPlatform)
              if (ios)
                // iOS Settings: a coloured tile, the state at the row's end.
                SettingsGroupRow(
                  icon: page.filledIcon,
                  tint: page.tint,
                  title: page.title(context),
                  value: switch (page) {
                    ReaderSettingsSection.translation
                        when ref.watch(pageTranslationPossibleProvider) !=
                            false =>
                      translationRowSubtitle(context, ref),
                    ReaderSettingsSection.toolbar =>
                      (enumOf(readerToolbarStyleKeyProvider) ??
                              ReaderToolbarStyle.classic)
                          .toLocale(context),
                    _ => null,
                  },
                  subtitle:
                      page == ReaderSettingsSection.translation &&
                          ref.watch(pageTranslationPossibleProvider) == false
                      ? translationRowSubtitle(context, ref)
                      : null,
                  trailing: const SettingsChevron(),
                  onTap: () => ReaderSettingsRoute(section: page).push(context),
                )
              else
                SettingsGroupRow(
                  icon: page.icon,
                  title: page.title(context),
                  subtitle: page == ReaderSettingsSection.advanced
                      ? context.l10n.readerGesturesAndDisplay
                      : page == ReaderSettingsSection.translation
                      ? translationRowSubtitle(context, ref)
                      : page == ReaderSettingsSection.toolbar
                      ? (enumOf(readerToolbarStyleKeyProvider) ??
                                ReaderToolbarStyle.classic)
                            .toLocale(context)
                      : null,
                  trailing: page == ReaderSettingsSection.translation
                      ? const TranslationRowTrailing()
                      : const RowChevron(),
                  onTap: () => ReaderSettingsRoute(section: page).push(context),
                ),
        ],
      ),
      SettingsGroupHeading(label: context.l10n.readerGroupDisplay),
      SettingsGroupCard(
        children: [
          SettingsHighlightTarget(
            id: 'readerBackgroundColor',
            child: ReaderChoiceChips<ReaderBackgroundColor>(
              label: context.l10n.readerBackgroundColor,
              values: const [
                ReaderBackgroundColor.black,
                ReaderBackgroundColor.gray,
                ReaderBackgroundColor.white,
                ReaderBackgroundColor.automatic,
              ],
              selected:
                  enumOf(readerBackgroundColorKeyProvider) ??
                  ReaderBackgroundColor.black,
              labelOf: (v) => v.toLocale(context),
              onSelected: setEnum(readerBackgroundColorKeyProvider.notifier),
            ),
          ),
          SettingsHighlightTarget(
            id: 'readerFullscreen',
            child: ReaderBoolTile(
              title: context.l10n.readerFullscreen,
              value: fullscreen,
              onChanged: ref.read(readerFullscreenProvider.notifier).update,
            ),
          ),
          if (fullscreen)
            SettingsHighlightTarget(
              id: 'showContentInCutoutArea',
              child: ReaderBoolTile(
                indent: true,
                title: context.l10n.showContentInCutoutArea,
                value: ref.watch(drawUnderCutoutProvider).ifNull(true),
                onChanged: ref.read(drawUnderCutoutProvider.notifier).update,
              ),
            ),
          if (!kIsWeb && (isAndroidRuntime || Platform.isIOS))
            const SettingsHighlightTarget(
              id: 'ignoreSafeArea',
              child: ReaderIgnoreSafeAreaTile(),
            ),
        ],
      ),
      const SizedBox(height: 16),
      SettingsGroupCard(
        children: [
          if (!kIsWeb && (isAndroidRuntime || Platform.isIOS))
            const SettingsHighlightTarget(
              id: 'keepScreenOn',
              child: ReaderKeepScreenOnTile(),
            ),
          SettingsHighlightTarget(
            id: 'showPageNumber',
            child: ReaderBoolTile(
              title: context.l10n.showPageNumber,
              value: ref.watch(showPageNumberProvider).ifNull(true),
              onChanged: ref.read(showPageNumberProvider.notifier).update,
            ),
          ),
          SettingsHighlightTarget(
            id: 'scrollIndicator',
            child: ReaderBoolTile(
              title: context.l10n.scrollIndicator,
              subtitle: context.l10n.scrollIndicatorSubtitle,
              value: ref.watch(scrollIndicatorProvider).ifNull(false),
              onChanged: ref.read(scrollIndicatorProvider.notifier).update,
            ),
          ),
          const SettingsHighlightTarget(
            id: 'readerOverlay',
            child: ReaderInitialOverlayTile(),
          ),
        ],
      ),
      SettingsGroupHeading(label: context.l10n.readerGroupReading),
      SettingsGroupCard(
        children: [
          SettingsHighlightTarget(
            id: 'readerPagesAhead',
            child: ReaderIntSliderTile(
              title: context.l10n.readerPagesAhead,
              value:
                  ref.watch(readerPagesAheadProvider) ??
                  DBKeys.readerPagesAhead.initial,
              min: 1,
              max: 15,
              labelOf: (v) => context.l10n.flashEveryPages(v),
              onChanged: ref.read(readerPagesAheadProvider.notifier).update,
            ),
          ),
          SettingsHighlightTarget(
            id: 'alwaysShowChapterTransition',
            child: ReaderBoolTile(
              title: context.l10n.alwaysShowChapterTransition,
              value: ref
                  .watch(alwaysShowChapterTransitionProvider)
                  .ifNull(true),
              onChanged: ref
                  .read(alwaysShowChapterTransitionProvider.notifier)
                  .update,
            ),
          ),
          SettingsHighlightTarget(
            id: 'skipDuplicateChapters',
            child: ReaderBoolTile(
              title: context.l10n.skipDuplicateChapters,
              subtitle: context.l10n.skipDuplicateChaptersSubtitle,
              value: ref.watch(skipDuplicateChaptersProvider).ifNull(true),
              onChanged: ref
                  .read(skipDuplicateChaptersProvider.notifier)
                  .update,
            ),
          ),
          SettingsHighlightTarget(
            id: 'recommendAfterLastChapter',
            child: ReaderBoolTile(
              title: context.l10n.recommendAfterLastChapter,
              subtitle: context.l10n.recommendAfterLastChapterSubtitle,
              value: ref.watch(recommendAfterLastChapterProvider).ifNull(true),
              onChanged: ref
                  .read(recommendAfterLastChapterProvider.notifier)
                  .update,
            ),
          ),
          if (supportsAppleGlass(context))
            SettingsHighlightTarget(
              id: 'floatingStartButton',
              child: ReaderBoolTile(
                title: context.l10n.floatingStartButton,
                subtitle: context.l10n.floatingStartButtonSubtitle,
                value: ref.watch(floatingStartButtonProvider).ifNull(false),
                onChanged: ref
                    .read(floatingStartButtonProvider.notifier)
                    .update,
              ),
            ),
        ],
      ),
    ];
    List<Widget> pagedPage() => [
      SettingsGroupCard(
        children: [
          SettingsHighlightTarget(
            id: 'imageScaleType',
            child: ReaderChoiceChips<ImageScaleType>(
              label: context.l10n.imageScaleType,
              values: ImageScaleType.values,
              selected:
                  enumOf(imageScaleTypeKeyProvider) ?? ImageScaleType.fitScreen,
              labelOf: (v) => v.toLocale(context),
              onSelected: setEnum(imageScaleTypeKeyProvider.notifier),
            ),
          ),
          SettingsHighlightTarget(
            id: 'pageLayout',
            child: ReaderChoiceChips<PageLayout>(
              label: context.l10n.pageLayout,
              values: PageLayout.values,
              selected: enumOf(pageLayoutKeyProvider) ?? PageLayout.automatic,
              labelOf: (v) => v.toLocale(context),
              onSelected: setEnum(pageLayoutKeyProvider.notifier),
            ),
          ),
          SettingsHighlightTarget(
            id: 'centerMarginType',
            child: ReaderChoiceChips<CenterMarginType>(
              label: context.l10n.centerMarginType,
              values: CenterMarginType.values,
              selected:
                  enumOf(centerMarginTypeKeyProvider) ?? CenterMarginType.none,
              labelOf: (v) => v.toLocale(context),
              onSelected: setEnum(centerMarginTypeKeyProvider.notifier),
            ),
          ),
          SettingsHighlightTarget(
            id: 'cropBordersPaged',
            child: ReaderBoolTile(
              title: context.l10n.cropBorders,
              value: ref.watch(cropBordersProvider).ifNull(false),
              onChanged: ref.read(cropBordersProvider.notifier).update,
            ),
          ),
          SettingsHighlightTarget(
            id: 'animatePageTransitions',
            child: ReaderBoolTile(
              title: context.l10n.animatePageTransitions,
              value: ref.watch(animatePageTransitionsProvider).ifNull(true),
              onChanged: ref
                  .read(animatePageTransitionsProvider.notifier)
                  .update,
            ),
          ),
          if (ref.watch(animatePageTransitionsProvider).ifNull(true))
            SettingsHighlightTarget(
              id: 'pageAnimation',
              child: ReaderChoiceChips<PageTurnAnimation>(
                label: context.l10n.pageAnimation,
                values: PageTurnAnimation.values,
                selected:
                    enumOf(pageTurnAnimationKeyProvider) ??
                    PageTurnAnimation.slide,
                labelOf: (v) => v.toLocale(context),
                onSelected: setEnum(pageTurnAnimationKeyProvider.notifier),
              ),
            ),
        ],
      ),
      const SizedBox(height: 16),
      SettingsGroupCard(
        children: [
          SettingsHighlightTarget(
            id: 'pagedDoubleTapToZoom',
            child: ReaderBoolTile(
              title: context.l10n.doubleTapToZoom,
              value: ref.watch(pagedDoubleTapToZoomProvider).ifNull(true),
              onChanged: ref.read(pagedDoubleTapToZoomProvider.notifier).update,
            ),
          ),
          SettingsHighlightTarget(
            id: 'pagedPinchToZoom',
            child: ReaderBoolTile(
              title: context.l10n.pinchToZoom,
              value: ref.watch(pagedPinchToZoomProvider).ifNull(true),
              onChanged: ref.read(pagedPinchToZoomProvider.notifier).update,
            ),
          ),
          SettingsHighlightTarget(
            id: 'disableZoomIn',
            child: ReaderBoolTile(
              title: context.l10n.disableZoomIn,
              value: disableZoomIn,
              onChanged: ref.read(disableZoomInProvider.notifier).update,
            ),
          ),
          // Keep these editable while zoom-in is off so users can reset ignored values.
          SettingsHighlightTarget(
            id: 'pagedDisableZoomOut',
            child: ReaderBoolTile(
              title: context.l10n.disableZoomOut,
              value: ref.watch(pagedDisableZoomOutProvider).ifNull(false),
              onChanged: ref.read(pagedDisableZoomOutProvider.notifier).update,
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),
      SettingsGroupCard(
        children: [
          SettingsHighlightTarget(
            id: 'splitWidePages',
            child: ReaderBoolTile(
              title: context.l10n.splitWidePages,
              value: splitPaged,
              onChanged: ref.read(dualPageSplitPagedProvider.notifier).update,
            ),
          ),
          if (splitPaged)
            SettingsHighlightTarget(
              id: 'invertSplitPages',
              child: ReaderBoolTile(
                indent: true,
                title: context.l10n.invertSplitPagesPlacement,
                value: ref.watch(dualPageInvertPagedProvider).ifNull(false),
                onChanged: ref
                    .read(dualPageInvertPagedProvider.notifier)
                    .update,
              ),
            ),
          SettingsHighlightTarget(
            id: 'rotateWidePages',
            child: ReaderBoolTile(
              title: context.l10n.rotateWidePagesToFit,
              value: rotateWide,
              onChanged: ref.read(rotateWidePagesProvider.notifier).update,
            ),
          ),
          if (rotateWide)
            SettingsHighlightTarget(
              id: 'invertWidePageRotation',
              child: ReaderBoolTile(
                indent: true,
                title: context.l10n.invertWidePageRotation,
                value: ref.watch(rotateWideInvertProvider).ifNull(false),
                onChanged: ref.read(rotateWideInvertProvider.notifier).update,
              ),
            ),
          SettingsHighlightTarget(
            id: 'dualPageSpread',
            child: ReaderBoolTile(
              title: context.l10n.dualPageSpreadInLandscape,
              value: ref.watch(trueDualPageSpreadProvider).ifNull(false),
              onChanged: ref.read(trueDualPageSpreadProvider.notifier).update,
            ),
          ),
          SettingsHighlightTarget(
            id: 'invertDoublePages',
            child: ReaderBoolTile(
              title: context.l10n.invertDoublePages,
              value: ref.watch(invertDoublePagesProvider).ifNull(false),
              onChanged: ref.read(invertDoublePagesProvider.notifier).update,
            ),
          ),
          SettingsHighlightTarget(
            id: 'offsetDoublePages',
            child: ReaderBoolTile(
              title: context.l10n.offsetDoublePages,
              value: ref.watch(offsetDoublePagesProvider).ifNull(false),
              onChanged: ref.read(offsetDoublePagesProvider.notifier).update,
            ),
          ),
        ],
      ),
    ];
    List<Widget> webtoonPage() => [
      SettingsGroupCard(
        children: [
          SettingsHighlightTarget(
            id: 'webtoonScaleType',
            child: ReaderChoiceChips<WebtoonScaleType>(
              label: context.l10n.webtoonScaleType,
              values: WebtoonScaleType.values,
              selected:
                  enumOf(webtoonScaleTypeKeyProvider) ??
                  WebtoonScaleType.fitScreen,
              labelOf: (v) => v.toLocale(context),
              onSelected: setEnum(webtoonScaleTypeKeyProvider.notifier),
            ),
          ),
          // Original-size pages never widen, so a width cap has no effect.
          SettingsHighlightTarget(
            id: 'longStripWidthLimit',
            child: LongStripWidthLimitSlider(
              enabled:
                  (enumOf(webtoonScaleTypeKeyProvider) ??
                      WebtoonScaleType.fitScreen) !=
                  WebtoonScaleType.originalSize,
              usePixels: ref
                  .watch(longStripWidthLimitUsePixelsProvider)
                  .ifNull(),
              percent:
                  ref.watch(longStripWidthLimitPercentProvider) ??
                  DBKeys.longStripWidthLimitPercent.initial,
              px:
                  ref.watch(longStripWidthLimitPxProvider) ??
                  DBKeys.longStripWidthLimitPx.initial,
              onUnitChanged: ref
                  .read(longStripWidthLimitUsePixelsProvider.notifier)
                  .update,
              onPercentCommitted: (v) => ref
                  .read(longStripWidthLimitPercentProvider.notifier)
                  .update(v.clamp(10, 100)),
              onPxCommitted: (v) => ref
                  .read(longStripWidthLimitPxProvider.notifier)
                  .update(v.clamp(200, 2000)),
            ),
          ),
          if (ref.watch(textureLimitProvider).value != null)
            ReaderBoolTile(
              title: context.l10n.splitTallImages,
              value: ref.watch(splitTallImagesProvider).ifNull(true),
              onChanged: ref.read(splitTallImagesProvider.notifier).update,
            ),
          SettingsHighlightTarget(
            id: 'cropBordersLongStrip',
            child: ReaderBoolTile(
              title: context.l10n.cropBorders,
              value: ref.watch(cropBordersWebtoonProvider).ifNull(false),
              onChanged: ref.read(cropBordersWebtoonProvider.notifier).update,
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),
      SettingsGroupCard(
        children: [
          SettingsHighlightTarget(
            id: 'longStripDoubleTapToZoom',
            child: ReaderBoolTile(
              title: context.l10n.doubleTapToZoom,
              value: ref.watch(longStripDoubleTapToZoomProvider).ifNull(true),
              onChanged: ref
                  .read(longStripDoubleTapToZoomProvider.notifier)
                  .update,
            ),
          ),
          SettingsHighlightTarget(
            id: 'longStripPinchToZoom',
            child: ReaderBoolTile(
              title: context.l10n.pinchToZoom,
              value: ref.watch(longStripPinchToZoomProvider).ifNull(true),
              onChanged: ref.read(longStripPinchToZoomProvider.notifier).update,
            ),
          ),
          SettingsHighlightTarget(
            id: 'longStripDisableZoomOut',
            child: ReaderBoolTile(
              title: context.l10n.disableZoomOut,
              value: ref.watch(longStripDisableZoomOutProvider).ifNull(false),
              onChanged: ref
                  .read(longStripDisableZoomOutProvider.notifier)
                  .update,
            ),
          ),
        ],
      ),
    ];
    List<Widget> advancedPage() => [
      SettingsGroupCard(
        children: [
          SettingsHighlightTarget(
            id: 'swipeBack',
            child: ReaderChoiceChips<ReaderSwipeBack>(
              label: context.l10n.swipeBack,
              values: ReaderSwipeBack.values,
              selected:
                  enumOf(readerSwipeBackKeyProvider) ?? ReaderSwipeBack.always,
              labelOf: (v) => v.toLocale(context),
              onSelected: setEnum(readerSwipeBackKeyProvider.notifier),
            ),
          ),
          SettingsHighlightTarget(
            id: 'holdToScroll',
            child: ReaderBoolTile(
              title: context.l10n.holdToScroll,
              subtitle: context.l10n.holdToScrollSubtitle,
              value: ref.watch(holdToScrollProvider).ifNull(false),
              onChanged: ref.read(holdToScrollProvider.notifier).update,
            ),
          ),
          SettingsHighlightTarget(
            id: 'showActionsOnLongTap',
            child: ReaderBoolTile(
              title: context.l10n.showActionsOnLongTap,
              value: ref.watch(readWithLongTapProvider).ifNull(true),
              onChanged: ref.read(readWithLongTapProvider.notifier).update,
            ),
          ),
          const SettingsHighlightTarget(
            id: 'swipeChapterToggle',
            child: SwipeChapterToggleTile(),
          ),
          const SettingsHighlightTarget(
            id: 'lastPageSwipe',
            child: ReaderLastPageSwipeTile(),
          ),
        ],
      ),
      const SizedBox(height: 16),
      SettingsGroupCard(
        children: [
          SettingsHighlightTarget(
            id: 'forceHorizontalSeekbar',
            child: ReaderBoolTile(
              title: context.l10n.forceHorizontalSeekbar,
              value: forceHorizontal,
              onChanged: ref
                  .read(forceHorizontalSeekbarProvider.notifier)
                  .update,
            ),
          ),
          if (!forceHorizontal) ...[
            SettingsHighlightTarget(
              id: 'showVerticalSeekbar',
              child: ReaderBoolTile(
                indent: true,
                title: context.l10n.showVerticalSeekbarInLandscape,
                value: ref
                    .watch(landscapeVerticalSeekbarProvider)
                    .ifNull(false),
                onChanged: ref
                    .read(landscapeVerticalSeekbarProvider.notifier)
                    .update,
              ),
            ),
            SettingsHighlightTarget(
              id: 'leftHandedVerticalSeekbar',
              child: ReaderBoolTile(
                indent: true,
                title: context.l10n.leftHandedVerticalSeekbar,
                value: ref
                    .watch(leftHandedVerticalSeekbarProvider)
                    .ifNull(false),
                onChanged: ref
                    .read(leftHandedVerticalSeekbarProvider.notifier)
                    .update,
              ),
            ),
          ],
        ],
      ),
      SettingsGroupHeading(label: context.l10n.readerGroupEInk),
      SettingsGroupCard(
        children: [
          SettingsHighlightTarget(
            id: 'flashOnPageChange',
            child: ReaderBoolTile(
              title: context.l10n.flashOnPageChange,
              value: flash,
              onChanged: ref.read(flashOnPageChangeProvider.notifier).update,
            ),
          ),
          if (flash) ...[
            SettingsHighlightTarget(
              id: 'flashDuration',
              child: ReaderIntSliderTile(
                title: context.l10n.flashDuration,
                value:
                    ref.watch(flashDurationProvider) ??
                    DBKeys.flashDuration.initial,
                min: 1,
                max: 15,
                labelOf: (v) =>
                    context.l10n.flashDurationMs(v * kFlashMsPerTick),
                onChanged: ref.read(flashDurationProvider.notifier).update,
              ),
            ),
            SettingsHighlightTarget(
              id: 'flashEvery',
              child: ReaderIntSliderTile(
                title: context.l10n.flashEvery,
                value:
                    ref.watch(flashPageIntervalProvider) ??
                    DBKeys.flashPageInterval.initial,
                min: 1,
                max: 10,
                labelOf: (v) => context.l10n.flashEveryPages(v),
                onChanged: ref.read(flashPageIntervalProvider.notifier).update,
              ),
            ),
            SettingsHighlightTarget(
              id: 'flashWith',
              child: ReaderChoiceChips<FlashColor>(
                label: context.l10n.flashWith,
                values: FlashColor.values,
                selected:
                    enumOf(flashColorKeyProvider) ?? FlashColor.values.first,
                labelOf: (v) => v.toLocale(context),
                onSelected: setEnum(flashColorKeyProvider.notifier),
              ),
            ),
          ],
        ],
      ),
      if (showNavigation) ...[
        SettingsGroupHeading(label: context.l10n.readerGroupNavigation),
        SettingsGroupCard(
          children: [
            if (showVolumeKeys) ...[
              const SettingsHighlightTarget(
                id: 'volumeTap',
                child: ReaderVolumeTapTile(),
              ),
              if (isVolumeTapEnabled)
                const SettingsHighlightTarget(
                  id: 'volumeTapInvert',
                  child: ReaderVolumeTapInvertTile(),
                ),
            ],
            if (isMouseWheelRuntime)
              const SettingsHighlightTarget(
                id: 'mouseScrollSpeed',
                child: ReaderMouseScrollSpeedSlider(),
              ),
          ],
        ),
      ],
    ];

    final topBar = showsMergedTopBar(context);
    final title = Text(section?.title(context) ?? context.l10n.reader);
    final actions = [
      if (section == ReaderSettingsSection.toolbar)
        const ReaderToolbarSaveButton(),
    ];
    final scaffold = ScrollUnderScaffold(
      appBar: topBar
          ? null
          : detailNavigationAppBar(context, title: title, actions: actions),
      body: SettingsHighlightScope(
        child: Center(
          child: ConstrainedBox(
            constraints: settingsPageConstraints(context),
            child: SettingsListView(
              padding: settingsPagePadding(context),
              children: [
                const DesktopPageLeadingGap(16),
                ...switch (section) {
                  null => mainPage(),
                  ReaderSettingsSection.tapZones => [
                    ReaderTapZonesPage(
                      longStripFirst:
                          highlight?.startsWith('longStrip') ?? false,
                    ),
                  ],
                  ReaderSettingsSection.toolbar => const [ReaderToolbarPage()],
                  ReaderSettingsSection.sidePadding => const [
                    ReaderSidePaddingPage(),
                  ],
                  ReaderSettingsSection.paged => pagedPage(),
                  ReaderSettingsSection.webtoon => webtoonPage(),
                  ReaderSettingsSection.translation => const [
                    ReaderTranslationPage(),
                  ],
                  ReaderSettingsSection.advanced => advancedPage(),
                },
                const Gap(128),
              ],
            ),
          ),
        ),
      ),
    );
    return titleTopBarSlot(
      topBar: topBar,
      leading: detailNavigationBackButton(context),
      title: title,
      actions: actions,
      child: scaffold,
    );
  }
}

/// Off, on (with the language) or "Needs iOS 18" on older iPhones.
/// Page translation uses Apple's Vision and Translation: iPhone and iPad.
bool get translationOnThisPlatform => isMobileRuntime;

/// More › Translation, right under Reader in Server and Local mode alike:
/// an important setting, not one to dig for.
class TranslationSettingsRow extends ConsumerWidget
    implements SettingsTintedRow {
  const TranslationSettingsRow({super.key, this.tinted = false});

  /// iOS Settings' coloured icon, as on the More tab.
  final bool tinted;

  @override
  Color? get tint => tinted ? SettingsTint.mint : null;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = translationRowSubtitle(context, ref);
    // iOS Settings shows a short state (Off, a language) at the row's end;
    // the longer "needs" line stays under the title.
    final atEnd = tinted && ref.watch(pageTranslationPossibleProvider) != false;
    return SettingsGroupRow(
      key: const ValueKey('more-translation'),
      icon: tinted
          ? FluentIcons.translate_24_filled
          : ReaderSettingsSection.translation.icon,
      tint: tint,
      title: ReaderSettingsSection.translation.title(context),
      subtitle: atEnd ? null : status,
      value: atEnd ? status : null,
      trailing: atEnd ? null : const TranslationRowTrailing(),
      // More on a wide screen: beside the list, like the other rows.
      selected: MoreSplitScope.selected(context, 'translation'),
      onTap: () => openMorePage(
        context,
        'translation',
        page: const ReaderSettingsScreen(
          section: ReaderSettingsSection.translation,
        ),
        otherwise: () => const ReaderSettingsRoute(
          section: ReaderSettingsSection.translation,
        ).push(context),
      ),
    );
  }
}

/// The chevron on a row that opens Translation.
class TranslationRowTrailing extends StatelessWidget {
  const TranslationRowTrailing({super.key});

  @override
  Widget build(BuildContext context) => const SettingsChevron();
}

String translationRowSubtitle(BuildContext context, WidgetRef ref) {
  if (ref.watch(pageTranslationPossibleProvider) == false) {
    return localText(
      context,
      'Needs iOS 18, Google Cloud or AI Translate',
      'Butuh iOS 18, Google Cloud, atau AI Translate',
    );
  }
  if (!(ref.watch(pageTranslationEnabledProvider) ?? false)) {
    return localText(context, 'Off', 'Mati');
  }
  final target = ref.watch(pageTranslationTargetProvider);
  return translationTargets[target] ?? target;
}
