// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:math';
import 'dart:ui';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoSlider;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/app_sizes.dart';
import '../../../../../../constants/db_keys.dart';
import '../../../../../../constants/enum.dart';
import '../../../../../../routes/router_config.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/misc/toast/toast.dart';
import '../../../../../../utils/motion/reduce_motion.dart';
import '../../../../../../utils/platform/platform_runtime.dart';
import '../../../../../../utils/theme/brand.dart';
import '../../../../../../utils/theme/reader_overlay_colors.dart';
import '../../../../../../widgets/app_bottom_sheet.dart';
import '../../../../../../widgets/in_app_web_view.dart';
import '../../../../../../widgets/ios/apple_glass_capability.dart';
import '../../../../../../widgets/ios/apple_glass_surface.dart';
import '../../../../../../widgets/ios/apple_glass_toolbar.dart';
import '../../../../../../widgets/ios/side_bar.dart';
import '../../../../../../widgets/panel/panel_rows.dart';
import '../../../../../../widgets/panel/panel_sheet.dart';
import '../../../../../../widgets/popup_widgets/app_dialog.dart';
import '../../../../../../widgets/popup_widgets/radio_list_popup.dart';
import '../../../../../settings/presentation/reader/reader_settings_screen.dart';
import '../../../../../settings/presentation/reader/widgets/reader_general_prefs/reader_general_prefs.dart';
import '../../../../../settings/presentation/reader/widgets/reader_left_handed_seekbar_tile/reader_left_handed_seekbar_tile.dart';
import '../../../../../settings/presentation/reader/widgets/reader_orientation/reader_orientation.dart';
import '../../../../../settings/presentation/reader/widgets/reader_paged_prefs/reader_paged_prefs.dart';
import '../../../../../settings/presentation/reader/widgets/reader_tap_zones/reader_tap_zones_editor.dart';
import '../../../../../settings/presentation/reader/widgets/reader_toolbar/reader_toolbar_prefs.dart';
import '../../../../../settings/presentation/reader/widgets/reader_webtoon_prefs/reader_webtoon_prefs.dart';
import '../../../../domain/chapter/chapter_model.dart';
import '../../../../domain/chapter_page/chapter_page_model.dart';
import '../../../../domain/manga/manga_model.dart';
import '../../../../widgets/download_status_icon.dart';
import '../../../manga_details/controller/manga_details_controller.dart';
import '../../../manga_details/controller/scanlator_dedup.dart';
import '../../../manga_details/widgets/source_menu.dart';
import '../../bookmarks/reader_bookmarks.dart';
import '../../controller/auto_scroll_controller.dart';
import '../../controller/reader_settings_model.dart';
import '../../sharpen/page_sharpness_line.dart';
import '../../translation/page_translation_options.dart';
import '../../translation/page_translation_settings.dart';
import '../../utils/reader_mode_kind.dart';
import '../brand_page_seekbar.dart';
import '../reader_mode/infinity_continuous/measure_size.dart';
import 'apple_glass_reader_slider.dart';
import 'chrome_extents.dart';
import 'reader_bookmark_button.dart';
import 'reader_chapter_link.dart';
import 'reader_panel_rows.dart';
import 'reader_side_seekbar.dart';

/// The reader's bottom toolbar: the seek bar and the buttons chosen in
/// Settings › Reader › Bottom toolbar. Server and Local series share it.
class ReaderBottomControls extends ConsumerWidget {
  const ReaderBottomControls({
    super.key,
    required this.manga,
    required this.chapter,
    required this.chapterPages,
    required this.readerScanlatorGroup,
    required this.currentIndex,
    required this.totalPageCount,
    required this.useBottomSeekBar,
    required this.scrollDirection,
    required this.onPreviousChapter,
    required this.onNextChapter,
    required this.resolvedReaderMode,
    required this.reverseSeekBar,
    required this.onChanged,
    required this.onOpenSettings,
    required this.onOpenReaderMode,
    required this.onHideChrome,
    required this.bookmarks,
    this.floating = false,
  });

  final ReaderBookmarks bookmarks;

  final MangaDto manga;
  final ChapterDto chapter;
  final ChapterPagesDto chapterPages;
  final String readerScanlatorGroup;
  final int currentIndex;

  /// For infinity-scroll mode; null means use [chapterPages.chapter.pageCount].
  final int? totalPageCount;

  final bool useBottomSeekBar;
  final Axis scrollDirection;

  /// Null when there is no chapter that way; the button renders disabled.
  final VoidCallback? onPreviousChapter;
  final VoidCallback? onNextChapter;

  final ReaderMode resolvedReaderMode;
  final bool reverseSeekBar;

  final ValueChanged<int> onChanged;

  final VoidCallback onOpenSettings;

  final VoidCallback onOpenReaderMode;

  /// Auto scroll waits for the controls to hide, so starting it hides them.
  final VoidCallback onHideChrome;
  final bool floating;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final paged = isPagedReaderMode(resolvedReaderMode);
    final accent = floating
        ? ReaderOverlayColors.seekBarAccent
        : context.theme.colorScheme.primary;

    final settingsProvider = readerSettingsModelProvider(chapter.mangaId);
    final settings = ref.watch(settingsProvider);
    final doublePages =
        paged &&
        !settings.dualPageSplitPaged &&
        settings.pageLayout.showsDoublePages(
          horizontal: scrollDirection == Axis.horizontal,
          landscape: context.width > context.height,
          trueDualPageSpread: settings.trueDualPageSpread,
        );

    AppleGlassToolbarAction action(
      ReaderToolbarButton button, {
      required VoidCallback? onPressed,
      bool active = false,
      String? label,
      String? symbol,
      IconData? icon,
    }) => AppleGlassToolbarAction(
      id: 'reader-${button.name}',
      symbol: symbol ?? button.symbol,
      label: label ?? button.toLocale(context),
      color: active ? accent : null,
      fallbackIcon: icon ?? button.icon,
      onPressed: onPressed,
    );

    Future<void> pick<T>(
      ReaderToolbarButton button, {
      required List<T> options,
      required T value,
      required String Function(T) label,
      required ValueChanged<T> onPicked,
      Widget? header,
    }) => showAppDialog<void>(
      context: context,
      builder: (dialog) => RadioListPopup<T>(
        title: button.toLocale(context),
        header: header,
        optionList: options,
        value: value,
        getOptionTitle: label,
        onChange: (next) {
          Navigator.pop(dialog);
          onPicked(next);
        },
      ),
    );

    AppleGlassToolbarAction actionFor(ReaderToolbarButton button) {
      switch (button) {
        case ReaderToolbarButton.bookmark:
          return watchReaderBookmarkAction(
            context,
            ref,
            chapter: chapter,
            pages: bookmarks.pages,
            onOpenList: bookmarks.onOpenList,
          );
        case ReaderToolbarButton.bookmarkChapter:
          return watchChapterBookmarkAction(context, ref, chapter: chapter);
        case ReaderToolbarButton.chapters:
          return action(
            button,
            onPressed: () => showReaderChapterPicker(
              context: context,
              mangaId: chapter.mangaId,
              currentChapterId: chapter.id,
              readerScanlatorGroup: readerScanlatorGroup,
              transVertical: scrollDirection == Axis.vertical,
              floating: floating,
            ),
          );
        case ReaderToolbarButton.previousChapter:
          return action(button, onPressed: onPreviousChapter);
        case ReaderToolbarButton.nextChapter:
          return action(button, onPressed: onNextChapter);
        case ReaderToolbarButton.settings:
          return action(button, onPressed: onOpenSettings);
        case ReaderToolbarButton.autoScroll:
          final active = ref.watch(autoScrollActiveProvider);
          return action(
            button,
            active: active,
            symbol: active ? 'pause.circle' : null,
            icon: active ? FluentIcons.pause_circle_24_regular : null,
            label: paged ? l10n.autoAdvance : null,
            onPressed: () {
              ref.read(autoScrollActiveProvider.notifier).toggle();
              if (!active) onHideChrome();
            },
          );
        case ReaderToolbarButton.holdToScroll:
          final on = ref.watch(holdToScrollProvider).ifNull();
          return action(
            button,
            active: on && !paged,
            onPressed: paged
                ? null
                : () => ref.read(holdToScrollProvider.notifier).update(!on),
          );
        case ReaderToolbarButton.cropBorders:
          final on = paged
              ? ref.watch(cropBordersProvider).ifNull()
              : ref.watch(cropBordersWebtoonProvider).ifNull();
          return action(
            button,
            active: on,
            onPressed: () => paged
                ? ref.read(cropBordersProvider.notifier).update(!on)
                : ref.read(cropBordersWebtoonProvider.notifier).update(!on),
          );
        case ReaderToolbarButton.readingMode:
          return action(
            button,
            icon: _readerModeIcon(resolvedReaderMode),
            onPressed: onOpenReaderMode,
          );
        case ReaderToolbarButton.pageLayout:
          final layout =
              ref.watch(pageLayoutKeyProvider) ?? PageLayout.automatic;
          return action(
            button,
            symbol: switch (layout) {
              PageLayout.singlePage => 'doc',
              PageLayout.doublePages => 'book',
              PageLayout.automatic => 'rectangle.expand.vertical',
            },
            icon: _pageLayoutIcon(layout),
            onPressed: !paged || ref.watch(dualPageSplitPagedProvider).ifNull()
                ? null
                : () => pick<PageLayout>(
                    button,
                    options: PageLayout.values,
                    value: layout,
                    label: (value) => value.toLocale(context),
                    onPicked: ref.read(pageLayoutKeyProvider.notifier).update,
                  ),
          );
        case ReaderToolbarButton.offsetPages:
          final on = settings.offsetDoublePages;
          return action(
            button,
            active: on && doublePages,
            onPressed: doublePages
                ? () => ref
                      .read(settingsProvider.notifier)
                      .setOffsetDoublePages(!on)
                : null,
          );
        case ReaderToolbarButton.rotation:
          return action(
            button,
            onPressed: () => pick<ReaderOrientation>(
              button,
              options: ReaderOrientation.values,
              value:
                  ref.read(readerOrientationKeyProvider) ??
                  DBKeys.readerOrientation.initial,
              label: (value) => value.toLocale(context),
              onPicked: ref.read(readerOrientationKeyProvider.notifier).update,
            ),
          );
        case ReaderToolbarButton.background:
          return action(
            button,
            onPressed: () => pick<ReaderBackgroundColor>(
              button,
              options: ReaderBackgroundColor.values,
              value:
                  ref.read(readerBackgroundColorKeyProvider) ??
                  DBKeys.readerBackgroundColor.initial,
              label: (value) => value.toLocale(context),
              onPicked: ref
                  .read(readerBackgroundColorKeyProvider.notifier)
                  .update,
            ),
          );
        case ReaderToolbarButton.sharpen:
          final level =
              ref.watch(pageSharpenKeyProvider) ?? DBKeys.pageSharpen.initial;
          return action(
            button,
            active: level != PageSharpen.off,
            onPressed: kIsWeb
                ? null
                : () => pick<PageSharpen>(
                    button,
                    header: PageSharpnessLine(
                      page: chapterPages.pages.elementAtOrNull(currentIndex),
                    ),
                    options: PageSharpen.choices,
                    value: level,
                    label: (value) => value.toLocale(context),
                    onPicked: ref.read(pageSharpenKeyProvider.notifier).update,
                  ),
          );
        case ReaderToolbarButton.tapZones:
          return action(
            button,
            onPressed: () => showAppBottomSheet<void>(
              context: context,
              toBottomEdge: true,
              builder: (_) => ReaderTapZonesSheet(longStrip: !paged),
            ),
          );
        case ReaderToolbarButton.sidePadding:
          return action(
            button,
            // The page behind keeps its colours: it follows the slider.
            onPressed: () => showPanelSheet<void>(
              context: context,
              title: context.l10n.sidePadding,
              barrierColor: Colors.transparent,
              cards: (sheet) => [
                PanelCard(
                  children: [
                    ReaderSidePaddingRow(
                      titled: false,
                      longStrip: !paged,
                      landscape: sheet.isLandscape,
                    ),
                  ],
                ),
              ],
            ),
          );
        case ReaderToolbarButton.translation:
          return action(
            button,
            active:
                ref.watch(pageTranslationActiveProvider) &&
                !ref.watch(pageTranslationShowOriginalProvider),
            onPressed: () => showPageTranslationSheet(
              context,
              onAllSettings: () => const ReaderSettingsRoute(
                section: ReaderSettingsSection.translation,
              ).push(context),
            ),
          );
        case ReaderToolbarButton.webView:
          final (:link, :serverWebView) = watchReaderChapterLink(
            ref,
            manga: manga,
            chapter: chapter,
          );
          return action(
            button,
            onPressed: link == null
                ? null
                : () => openInAppWebView(
                    context,
                    link,
                    serverWebViewUrl: serverWebView,
                    toast: ref.read(toastProvider),
                  ),
          );
        case ReaderToolbarButton.share:
          final link = watchReaderChapterLink(
            ref,
            manga: manga,
            chapter: chapter,
          ).link;
          return action(
            button,
            onPressed: link == null
                ? null
                : () => shareReaderChapterLink(
                    context,
                    ref,
                    link: link,
                    title: chapter.name,
                  ),
          );
        case ReaderToolbarButton.close:
          return action(
            button,
            onPressed: () => Navigator.of(context).maybePop(),
          );
      }
    }

    final translation = ref.watch(pageTranslationPossibleProvider) ?? false;
    final style =
        ref.watch(readerToolbarStyleKeyProvider) ??
        DBKeys.readerToolbarStyle.initial;
    final layout = switch (style) {
      ReaderToolbarStyle.custom => ref.watch(customReaderToolbarProvider),
      ReaderToolbarStyle.classic => classicReaderToolbar(
        floating: floating,
        paged: paged,
        doublePages: doublePages,
        translation: translation,
      ),
      ReaderToolbarStyle.compact => ReaderToolbarLayout.compact,
    };
    var buttons = layout.buttons;
    if (!translation &&
        buttons.containsValue(ReaderToolbarButton.translation)) {
      // A Custom toolbar carried over to a device that cannot translate.
      buttons = {...buttons}
        ..removeWhere((_, b) => b == ReaderToolbarButton.translation);
    }
    bool besideSeekBar(int slot) =>
        layout.rowHasSeekBar(ReaderToolbarLayout.rowOf(slot));
    if (!useBottomSeekBar) {
      // A seek bar at the side has chapter buttons of its own.
      buttons = {...buttons}
        ..removeWhere(
          (slot, button) => besideSeekBar(slot) && button.changesChapter,
        );
    } else if (reverseSeekBar) {
      // Previous sits on the side where the bar starts.
      final ends = [
        for (final MapEntry(key: slot, value: button) in buttons.entries)
          if (besideSeekBar(slot) && button.changesChapter) slot,
      ];
      if (ends case [final one, final other]) {
        buttons = {...buttons, one: buttons[other]!, other: buttons[one]!};
      }
    }

    return ReaderBottomDock(
      currentIndex: currentIndex,
      pageCount: totalPageCount ?? chapterPages.chapter.pageCount,
      floating: floating,
      seekBarAtSide: !useBottomSeekBar,
      reverseSeekBar: reverseSeekBar,
      onChanged: onChanged,
      marks: useBottomSeekBar ? watchBookmarkMarks(ref, chapter) : const [],
      onMark: bookmarks.onMark,
      wayBack: watchReaderWayBack(
        context,
        ref,
        chapter: chapter,
        page: currentIndex,
        onBack: bookmarks.onBack,
      ),
      layout: ReaderToolbarLayout(
        buttons,
        seekBar: useBottomSeekBar ? layout.seekBar : null,
        even: layout.even,
      ),
      actionFor: actionFor,
    );
  }
}

class ReaderBottomDock extends ConsumerWidget {
  const ReaderBottomDock({
    super.key,
    required this.currentIndex,
    required this.pageCount,
    required this.floating,
    required this.reverseSeekBar,
    required this.onChanged,
    required this.layout,
    required this.actionFor,
    this.seekBarAtSide = false,
    this.percent = false,
    this.marks = const [],
    this.onMark,
    this.wayBack,
  });

  /// The bookmarked pages, drawn on the bar. A tap on one calls [onMark]
  /// instead of [onChanged].
  final List<int> marks;
  final ValueChanged<int>? onMark;

  /// Leads back from a bookmark: in the free part of the buttons' row if it
  /// has one wide enough, else above them.
  final AppleGlassToolbarAction? wayBack;

  /// The seek bar reads as percents of a book instead of page numbers.
  final bool percent;

  final int currentIndex;
  final int pageCount;
  final bool floating;
  final bool reverseSeekBar;
  final ValueChanged<int> onChanged;
  final ReaderToolbarLayout layout;
  final AppleGlassToolbarAction Function(ReaderToolbarButton) actionFor;

  /// The seek bar runs down the side of the page instead of along the bottom.
  final bool seekBarAtSide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final corner = ReaderCornerInset.of(context);
    final systemBottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final navSurface = readerNavSurface(context.theme.colorScheme);
    final rows = [
      for (final row in [0, 1])
        if (!layout.rowIsEmpty(row)) row,
    ];
    // Without Liquid Glass the buttons at the very bottom share one bar.
    final barRow = floating || rows.isEmpty || layout.rowHasSeekBar(rows.last)
        ? null
        : rows.last;

    Widget buttonFor(ReaderToolbarButton button, {required bool onBar}) {
      final action = actionFor(button);
      final plain = action.fallbackButton(context);
      if (onBar) return plain;
      return AppleGlassToolbarButton(
        id: action.id,
        symbol: action.symbol,
        label: action.label,
        color: action.color,
        pops: action.pops,
        hold: action.hold,
        onPressed: action.onPressed,
        dark: floating ? true : null,
        shade: floating ? ReaderOverlayColors.glassShade : null,
        fallback: Card(
          shape: const CircleBorder(),
          elevation: 0,
          color: navSurface,
          child: plain,
        ),
      );
    }

    final seekBar = floating
        ? AppleGlassReaderSlider(
            currentIndex: currentIndex,
            pageCount: pageCount,
            reversed: reverseSeekBar,
            shade: ReaderOverlayColors.glassShade,
            onChanged: onChanged,
            percent: percent,
            marks: marks,
            onMark: onMark,
            fallback: _FloatingPageSeekBar(
              percent: percent,
              currentIndex: currentIndex,
              pageCount: pageCount,
              reversed: reverseSeekBar,
              onChanged: onChanged,
            ),
          )
        : BrandPageSeekBar(
            currentValue: currentIndex,
            maxValue: pageCount,
            onChanged: onChanged,
            inverted: reverseSeekBar,
            capsuleColor: navSurface,
            percent: percent,
            marks: marks,
            onMark: onMark,
          );

    final wayBack = this.wayBack;
    final backButton = wayBack == null
        ? null
        : floating
        ? AppleGlassToolbar(
            key: const ValueKey('reader-way-back'),
            actions: [wayBack],
            dark: true,
            shade: ReaderOverlayColors.glassShade,
          )
        : Card(
            key: const ValueKey('reader-way-back'),
            shape: const StadiumBorder(),
            elevation: 0,
            margin: EdgeInsets.zero,
            color: navSurface,
            child: wayBack.fallbackButton(context),
          );

    Widget rowOf(int row, {double? backAt}) => SizedBox(
      height: kReaderToolbarButtonSize,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          return Stack(
            children: [
              if (layout.rowHasSeekBar(row))
                Positioned(
                  left: layout.seekBarSpan(width).left,
                  width: layout.seekBarSpan(width).width,
                  top: 0,
                  bottom: 0,
                  child: Center(child: seekBar),
                ),
              for (final MapEntry(key: slot, value: button)
                  in layout.buttons.entries)
                if (ReaderToolbarLayout.rowOf(slot) == row)
                  Positioned(
                    key: ValueKey(button),
                    left: layout.leftOf(slot, width),
                    top: 0,
                    width: kReaderToolbarButtonSize,
                    height: kReaderToolbarButtonSize,
                    child: buttonFor(button, onBar: row == barRow),
                  ),
              if (backAt != null)
                Positioned(
                  left: backAt,
                  top: 0,
                  bottom: 0,
                  width: wayBack!.width,
                  child: backButton!,
                ),
            ],
          );
        },
      ),
    );

    Widget measured(Widget child) => MeasureSize(
      onChange: (size) {
        if (!context.mounted) return;
        final current = ref.read(chromeExtentsProvider);
        ref
            .read(chromeExtentsProvider.notifier)
            .update(
              ChromeExtents(
                topInset: current.topInset,
                bottomInset: size.height,
              ),
            );
      },
      child: ExcludeFocus(child: child),
    );

    Widget belowWayBack(Widget child) => backButton == null
        ? child
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              backButton,
              const Gap(6),
              // As wide as it is without the button.
              SizedBox(width: double.infinity, child: child),
            ],
          );

    // Beside the page on an iPhone Duo; only the seek bar stays below it.
    if (floating && SideControls.aside(context)) {
      final seekBarBelow = !seekBarAtSide && layout.seekBar != null;
      final slots = layout.buttons.keys.toList()..sort();
      final tools = [for (final slot in slots) layout.buttons[slot]!];
      // The chapters before and after it are at its ends.
      Widget? chapter(ReaderToolbarButton button) =>
          seekBarBelow && tools.contains(button)
          ? buttonFor(button, onBar: false)
          : null;
      final previous = chapter(ReaderToolbarButton.previousChapter);
      final next = chapter(ReaderToolbarButton.nextChapter);
      return measured(
        belowWayBack(
          SideControls(
            atEnd: true,
            actions: [
              AppleGlassToolbar(
                joined: true,
                dark: true,
                shade: ReaderOverlayColors.glassShade,
                actions: [
                  for (final button in tools)
                    if (!seekBarBelow || !button.changesChapter)
                      actionFor(button),
                ],
              ),
            ],
            builder: (context, _, _) => Padding(
              padding: EdgeInsets.fromLTRB(
                corner.left + 8,
                0,
                corner.right + 8,
                systemBottomInset + 8,
              ),
              child: seekBarBelow
                  ? SizedBox(
                      height: kReaderToolbarButtonSize,
                      child: Row(
                        spacing: 4,
                        children: [
                          ?previous,
                          Expanded(child: Center(child: seekBar)),
                          ?next,
                        ],
                      ),
                    )
                  : null,
            ),
          ),
        ),
      );
    }

    // The side seek bar reaches down to this line, so the buttons gather in the
    // corner across from it.
    if (floating && seekBarAtSide) {
      final barAtLeft = ref.watch(leftHandedVerticalSeekbarProvider).ifNull();
      const edge = ReaderSideSeekBar.inset + 4;
      final clear =
          2 * ReaderSideSeekBar.inset +
          (context.isLandscapePhone
              ? ReaderSideSeekBar.shortWidth
              : ReaderSideSeekBar.width);
      return measured(
        belowWayBack(
          Padding(
            padding: EdgeInsets.fromLTRB(
              corner.left + (barAtLeft ? clear : edge),
              0,
              corner.right + (barAtLeft ? edge : clear),
              systemBottomInset + 8,
            ),
            child: Align(
              alignment: barAtLeft
                  ? Alignment.bottomRight
                  : Alignment.bottomLeft,
              heightFactor: 1,
              child: Wrap(
                textDirection: TextDirection.ltr,
                alignment: barAtLeft ? WrapAlignment.end : WrapAlignment.start,
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final slot in layout.buttons.keys.toList()..sort())
                    SizedBox.square(
                      key: ValueKey(layout.buttons[slot]),
                      dimension: kReaderToolbarButtonSize,
                      child: buttonFor(layout.buttons[slot]!, onBar: false),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    // A phone on its side has little height: both rows share one line, the
    // seek bar's row inside and the other row's buttons at the ends.
    final screen = MediaQuery.sizeOf(context);
    final oneLine =
        floating &&
        rows.length == 2 &&
        screen.shortestSide < 600 &&
        screen.width > screen.height;
    if (oneLine) {
      final inner = layout.rowHasSeekBar(0) ? 0 : 1;
      final bar = layout.seekBar;
      List<ReaderToolbarButton> side(int row, {required bool start}) {
        final slots = [
          for (final slot in layout.buttons.keys)
            if (ReaderToolbarLayout.rowOf(slot) == row) slot,
        ]..sort();
        bool atStart(int slot) {
          final column = slot % kReaderToolbarColumns;
          return bar != null && layout.rowHasSeekBar(row)
              ? column < bar.start % kReaderToolbarColumns
              : column < kReaderToolbarColumns / 2;
        }

        return [
          for (final slot in slots)
            if (atStart(slot) == start) layout.buttons[slot]!,
        ];
      }

      final outer = 1 - inner;
      Widget button(ReaderToolbarButton b) => Padding(
        key: ValueKey(b),
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: SizedBox.square(
          dimension: kReaderToolbarButtonSize,
          child: buttonFor(b, onBar: false),
        ),
      );
      final line = SizedBox(
        height: kReaderToolbarButtonSize,
        child: Row(
          children: [
            for (final b in [
              ...side(outer, start: true),
              ...side(inner, start: true),
            ])
              button(b),
            Expanded(
              child: bar == null
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Center(child: seekBar),
                    ),
            ),
            for (final b in [
              ...side(inner, start: false),
              ...side(outer, start: false),
            ])
              button(b),
          ],
        ),
      );
      return measured(
        belowWayBack(
          Padding(
            padding: EdgeInsets.fromLTRB(
              corner.left + 5,
              0,
              corner.right + 5,
              systemBottomInset + 8,
            ),
            child: line,
          ),
        ),
      );
    }

    Widget dock({({int row, double left})? back}) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final row in rows)
          if (row == barRow)
            Card(
              color: navSurface,
              elevation: 0,
              shape: const RoundedRectangleBorder(),
              margin: EdgeInsets.zero,
              child: Padding(
                padding:
                    KEdgeInsets.h16.size +
                    corner.copyWith(bottom: systemBottomInset),
                child: rowOf(row),
              ),
            )
          else
            Padding(
              padding: EdgeInsets.fromLTRB(
                corner.left + (floating ? 8 : 0),
                0,
                corner.right + (floating ? 8 : 0),
                row != rows.last ? (floating ? 6 : 8) : 0,
              ),
              child: rowOf(row, backAt: row == back?.row ? back!.left : null),
            ),
        if (barRow == null) Gap(systemBottomInset + (floating ? 8 : 0)),
      ],
    );

    if (wayBack == null) return measured(dock());
    return measured(
      LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth - corner.horizontal - 16;
          for (final row in rows) {
            if (!floating || layout.rowHasSeekBar(row)) continue;
            final left = layout.roomBetween(row, width, wayBack.width + 12);
            if (left != null) {
              return dock(back: (row: row, left: left + 6));
            }
          }
          return belowWayBack(dock());
        },
      ),
    );
  }
}

class _FloatingPageSeekBar extends StatelessWidget {
  const _FloatingPageSeekBar({
    required this.percent,
    required this.currentIndex,
    required this.pageCount,
    required this.reversed,
    required this.onChanged,
  });

  final bool percent;
  final int currentIndex;
  final int pageCount;
  final bool reversed;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    if (pageCount < 1) return const SizedBox.shrink();
    final lastIndex = pageCount - 1;
    final current = currentIndex.clamp(0, lastIndex);
    final position = reversed ? lastIndex - current : current;
    const numberStyle = TextStyle(
      color: OnImage.text,
      fontSize: 13,
      fontWeight: FontWeight.w600,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    void moveTo(double value) {
      final index = value.round();
      onChanged(reversed ? lastIndex - index : index);
    }

    final now = percent ? '$current%' : '${current + 1}';
    final end = percent ? '$lastIndex%' : '$pageCount';
    final slides = lastIndex == 0 ? null : moveTo;
    final max = (lastIndex > 0 ? lastIndex : 1).toDouble();
    return _SeekBarPanel(
      child: Row(
        textDirection: TextDirection.ltr,
        children: [
          Text(reversed ? end : now, style: numberStyle),
          Expanded(
            child: Semantics(
              label: percent ? now : context.l10n.page(current + 1),
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: isAndroidRuntime
                    ? SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          activeTrackColor: ReaderOverlayColors.seekBarAccent,
                          inactiveTrackColor: ReaderOverlayColors.seekBarAccent
                              .withValues(alpha: .28),
                          thumbColor: ReaderOverlayColors.seekBarAccent,
                          trackHeight: 10,
                          thumbSize: const WidgetStatePropertyAll(Size(4, 28)),
                        ),
                        child: Slider(
                          value: position.toDouble(),
                          max: max,
                          onChanged: slides,
                        ),
                      )
                    : CupertinoSlider(
                        value: position.toDouble(),
                        max: max,
                        activeColor: ReaderOverlayColors.seekBarAccent,
                        onChanged: slides,
                      ),
              ),
            ),
          ),
          Text(reversed ? now : end, style: numberStyle),
        ],
      ),
    );
  }
}

class _SeekBarPanel extends StatelessWidget {
  const _SeekBarPanel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    Widget panel(Color color) => Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      color: color,
      child: child,
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: isAndroidRuntime
          ? panel(ReaderOverlayColors.solidPanel)
          : BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
              child: panel(ReaderOverlayColors.seekBarSurface),
            ),
    );
  }
}

IconData _readerModeIcon(ReaderMode mode) => switch (mode) {
  ReaderMode.webtoon ||
  ReaderMode.continuousVertical => FluentIcons.globe_24_regular,
  ReaderMode.singleHorizontalLTR ||
  ReaderMode.singleHorizontalRTL ||
  ReaderMode.singleVertical ||
  ReaderMode.continuousHorizontalLTR ||
  ReaderMode.continuousHorizontalRTL => FluentIcons.book_open_24_regular,
  ReaderMode.defaultReader => FluentIcons.book_open_24_regular,
};

IconData _pageLayoutIcon(PageLayout pageLayout) => switch (pageLayout) {
  PageLayout.singlePage => FluentIcons.document_one_page_24_regular,
  PageLayout.doublePages => FluentIcons.book_open_24_regular,
  PageLayout.automatic => FluentIcons.arrow_autofit_content_24_regular,
};

Future<void> showReaderChapterPicker({
  required BuildContext context,
  required int mangaId,
  required int currentChapterId,
  required String readerScanlatorGroup,
  required bool transVertical,
  bool floating = false,
}) {
  final readerContext = context;
  Widget chapterList(ScrollController? scrollController) => Consumer(
    builder: (context, ref, _) {
      // Keep the open chapter visible even if it is outside the scanlator filter.
      final chapters = ref.watch(
        mangaChapterListWithFilterProvider(
          mangaId: mangaId,
          keepChapterId: currentChapterId,
          readerScanlatorGroup: readerScanlatorGroup,
        ),
      );
      return chapters.showUiWhenData(
        context,
        (items) => _ReaderChapterSheet(
          chapters: items ?? const [],
          currentChapterId: currentChapterId,
          readerContext: readerContext,
          scrollController: scrollController,
          transVertical: transVertical,
          floating: floating,
          sourceLabel: (chapter) =>
              chapterSourceLabel(context, ref, mangaId, chapter),
          refreshChapters: (chapter) async {
            final reload = ref.refresh(
              mangaChapterListProvider(mangaId: chapter.mangaId).future,
            );
            await reload;
          },
        ),
        refresh: () =>
            ref.invalidate(mangaChapterListProvider(mangaId: mangaId)),
      );
    },
  );
  if (floating) {
    return showFloatingReaderChapterPicker<void>(
      context: context,
      builder: (_) => chapterList(null),
    );
  }
  return showAppBottomSheet<void>(
    context: context,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.46,
      minChildSize: 0.26,
      maxChildSize: 0.82,
      builder: (context, scrollController) => chapterList(scrollController),
    ),
  );
}

/// The reader's chapter list as the chapter button's own iOS menu, so the
/// glass grows out of the button and folds back into it as system menus do.
/// Empty until the chapters load; the button then opens the Flutter list.
List<AppleGlassToolbarMenuItem> readerChapterMenu({
  required BuildContext context,
  required WidgetRef ref,
  required int mangaId,
  required int currentChapterId,
  required String readerScanlatorGroup,
  required bool transVertical,
}) {
  final chapters = ref
      .watch(
        mangaChapterListWithFilterProvider(
          mangaId: mangaId,
          keepChapterId: currentChapterId,
          readerScanlatorGroup: readerScanlatorGroup,
        ),
      )
      .value;
  if (chapters == null || chapters.isEmpty) return const [];
  AppleGlassToolbarMenuItem item(ChapterDto chapter) {
    final current = chapter.id == currentChapterId;
    final read = chapter.user.isRead.ifNull();
    final lastPageRead = chapter.user.lastPageRead.getValueOnNullOrNegative();
    final details = [
      ?chapterSourceLabel(context, ref, mangaId, chapter),
      if (lastPageRead > 0) context.l10n.page(lastPageRead + 1),
    ];
    return AppleGlassToolbarMenuItem(
      id: 'chapter-${chapter.id}',
      title: chapter.name,
      subtitle: details.isEmpty ? null : details.join(' • '),
      symbol: read ? 'checkmark.circle' : 'circle',
      fallbackIcon: read
          ? FluentIcons.checkmark_circle_24_regular
          : FluentIcons.circle_24_regular,
      selected: current,
      onSelected: () {
        if (current || !context.mounted) return;
        ReaderRoute(
          mangaId: chapter.mangaId,
          chapterId: chapter.id,
          readerScanlatorGroup: scanlatorGroupOf(chapter),
          showReaderLayoutAnimation: true,
          transVertical: transVertical,
        ).pushReplacement(context);
      },
    );
  }

  final items = [for (final chapter in chapters) item(chapter)];
  final currentIndex = chapters.indexWhere(
    (chapter) => chapter.id == currentChapterId,
  );
  // A menu always opens at its top: a chapter far down the list also shows
  // with its neighbours in a section above the full list.
  if (currentIndex < 8) return items;
  AppleGlassToolbarMenuItem section(
    String id,
    List<AppleGlassToolbarMenuItem> children,
  ) => AppleGlassToolbarMenuItem(
    id: id,
    title: '',
    symbol: '',
    fallbackIcon: FluentIcons.list_24_regular,
    inline: true,
    children: children,
  );
  return [
    section(
      'chapters-near',
      items.sublist(currentIndex - 2, min(items.length, currentIndex + 3)),
    ),
    section('chapters-all', items),
  ];
}

Future<T?> showFloatingReaderChapterPicker<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  final glass = appleGlassEnabled(context);
  final still = context.reduceMotion;
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.transparent,
    // Long enough for the glass to grow out of the chapter button and
    // settle, as a Liquid Glass menu does; Reduce Motion only fades.
    transitionDuration: still
        ? const Duration(milliseconds: 150)
        : const Duration(milliseconds: 380),
    transitionBuilder: (context, animation, _, child) =>
        still ? FadeTransition(opacity: animation, child: child) : child,
    pageBuilder: (context, animation, _) {
      // The list shows once the glass has room for it, and leaves first.
      final content = CurvedAnimation(
        parent: animation,
        curve: const Interval(.3, 1, curve: Curves.easeOut),
        reverseCurve: const Interval(.5, 1, curve: Curves.easeIn),
      );
      Widget list(BuildContext context) => still
          ? builder(context)
          : _ChapterListReveal(closing: content, child: builder(context));
      final panel = Theme(
        data: ThemeData.dark(useMaterial3: true),
        child: glass
            ? AppleGlassSurface(
                child: Material(
                  color: ReaderOverlayColors.chapterPickerGlassTint,
                  borderRadius: BorderRadius.circular(AppleGlassSurface.radius),
                  clipBehavior: Clip.antiAlias,
                  child: Builder(builder: list),
                ),
              )
            : isAndroidRuntime
            ? Material(
                color: ReaderOverlayColors.solidPanel,
                borderRadius: BorderRadius.circular(28),
                clipBehavior: Clip.antiAlias,
                child: Builder(builder: list),
              )
            : ClipRRect(
                borderRadius: BorderRadius.circular(30),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                  child: Material(
                    color: ReaderOverlayColors.chapterPickerSurface,
                    child: Builder(builder: list),
                  ),
                ),
              ),
      );
      return SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.only(top: 5, left: 20, right: 20),
            child: LayoutBuilder(
              builder: (context, constraints) => ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: 286,
                  maxWidth: 286,
                  maxHeight: constraints.maxHeight * .67,
                ),
                child: still
                    ? panel
                    : _GrowFromChapterButton(
                        animation: animation,
                        child: panel,
                      ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _ReaderChapterSheet extends StatelessWidget {
  const _ReaderChapterSheet({
    required this.chapters,
    required this.currentChapterId,
    required this.sourceLabel,
    required this.readerContext,
    required this.scrollController,
    required this.transVertical,
    required this.refreshChapters,
    required this.floating,
  });

  final List<ChapterDto> chapters;
  final int currentChapterId;
  final String? Function(ChapterDto chapter) sourceLabel;
  final BuildContext readerContext;
  final ScrollController? scrollController;
  final bool transVertical;
  final Future<void> Function(ChapterDto chapter) refreshChapters;
  final bool floating;

  @override
  Widget build(BuildContext context) {
    Widget chapterRow(BuildContext context, int index) {
      final chapter = chapters[index];
      final isCurrent = chapter.id == currentChapterId;
      final lastPageRead = chapter.user.lastPageRead.getValueOnNullOrNegative();
      final details = [
        ?sourceLabel(chapter),
        if (lastPageRead > 0) context.l10n.page(lastPageRead + 1),
      ];
      final trailing = IconButtonTheme(
        data: IconButtonThemeData(
          style: ButtonStyle(
            minimumSize: const WidgetStatePropertyAll(Size.square(36)),
            fixedSize: const WidgetStatePropertyAll(Size.square(36)),
            padding: const WidgetStatePropertyAll(EdgeInsets.zero),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
        child: DownloadStatusIcon(
          updateData: () => refreshChapters(chapter),
          chapter: chapter,
          mangaId: chapter.mangaId,
          isDownloaded: chapter.user.isDownloaded.ifNull(),
        ),
      );
      void openChapter() {
        Navigator.of(context).pop();
        if (isCurrent) return;
        if (!readerContext.mounted) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!readerContext.mounted) return;
          ReaderRoute(
            mangaId: chapter.mangaId,
            chapterId: chapter.id,
            readerScanlatorGroup: scanlatorGroupOf(chapter),
            showReaderLayoutAnimation: true,
            transVertical: transVertical,
          ).pushReplacement(readerContext);
        });
      }

      return ReaderChapterPickerRow(
        title: chapter.name,
        subtitle: details.isEmpty ? null : details.join(' • '),
        current: isCurrent,
        complete: chapter.user.isRead.ifNull(),
        floating: floating,
        onSelected: openChapter,
        trailing: trailing,
      );
    }

    final pickerList = ReaderChapterPickerList(
      count: chapters.length,
      currentIndex: chapters.indexWhere(
        (chapter) => chapter.id == currentChapterId,
      ),
      floating: floating,
      controller: scrollController,
      itemBuilder: chapterRow,
    );
    if (floating) return pickerList;

    return Column(
      children: [
        AppSheetHeader(title: context.l10n.noOfChapters(chapters.length)),
        Expanded(child: pickerList),
      ],
    );
  }
}

class ReaderChapterPickerRow extends StatelessWidget {
  const ReaderChapterPickerRow({
    super.key,
    required this.title,
    required this.current,
    required this.complete,
    required this.floating,
    required this.onSelected,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final bool current;
  final bool complete;
  final bool floating;
  final VoidCallback onSelected;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.theme.colorScheme;
    final leading = Icon(
      floating && current
          ? FluentIcons.checkmark_24_regular
          : complete
          ? FluentIcons.checkmark_circle_24_regular
          : FluentIcons.circle_24_regular,
      size: 20,
    );
    final titleWidget = Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final subtitleWidget = subtitle == null
        ? null
        : Text(
            subtitle!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.textTheme.bodySmall,
          );
    if (floating) {
      return Ink(
        color: current ? ReaderOverlayColors.selectedChapterFill : null,
        child: Padding(
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  selected: current,
                  button: true,
                  child: InkWell(
                    onTap: onSelected,
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 44),
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        16,
                        8,
                        0,
                        8,
                      ),
                      child: Row(
                        children: [
                          ExcludeSemantics(child: leading),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [titleWidget, ?subtitleWidget],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      );
    }
    return ListTile(
      dense: true,
      visualDensity: const VisualDensity(horizontal: -1, vertical: -3),
      minLeadingWidth: 24,
      minVerticalPadding: 0,
      contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 8),
      selected: current,
      selectedTileColor: colorScheme.primaryContainer.withValues(alpha: 0.55),
      selectedColor: colorScheme.onPrimaryContainer,
      leading: leading,
      title: titleWidget,
      subtitle: subtitleWidget,
      trailing: trailing,
      onTap: onSelected,
    );
  }
}

class ReaderChapterPickerList extends StatelessWidget {
  const ReaderChapterPickerList({
    super.key,
    required this.count,
    required this.currentIndex,
    required this.floating,
    required this.itemBuilder,
    this.controller,
  });

  final int count;
  final int currentIndex;
  final bool floating;
  final IndexedWidgetBuilder itemBuilder;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    if (floating) {
      if (count == 0) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
          child: Text(
            context.l10n.noChaptersFound,
            textAlign: TextAlign.center,
          ),
        );
      }
      if (count <= 5) {
        return ListView.builder(
          primary: false,
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 8),
          itemCount: count,
          itemBuilder: itemBuilder,
        );
      }
      // Anchor near the bottom when there are too few later chapters to fill
      // the viewport below the current one.
      final reverse = currentIndex >= count - 5;
      int chapterIndex(int index) => reverse ? count - 1 - index : index;
      final first = (chapterIndex(currentIndex) - 1).clamp(0, count - 1);
      const center = ValueKey('reader-chapter-picker-center');
      return CustomScrollView(
        center: center,
        primary: false,
        reverse: reverse,
        scrollCacheExtent: const ScrollCacheExtent.pixels(112),
        semanticChildCount: count,
        slivers: [
          if (first > 0)
            SliverPadding(
              padding: const EdgeInsets.only(top: 8),
              sliver: SliverList.builder(
                itemCount: first,
                addSemanticIndexes: false,
                itemBuilder: (context, index) {
                  final chapter = chapterIndex(first - index - 1);
                  return IndexedSemantics(
                    index: chapter,
                    child: itemBuilder(context, chapter),
                  );
                },
              ),
            ),
          SliverPadding(
            key: center,
            padding: EdgeInsets.only(top: first == 0 ? 8 : 0, bottom: 8),
            sliver: SliverList.builder(
              itemCount: count - first,
              addSemanticIndexes: false,
              itemBuilder: (context, index) {
                final chapter = chapterIndex(first + index);
                return IndexedSemantics(
                  index: chapter,
                  child: itemBuilder(context, chapter),
                );
              },
            ),
          ),
        ],
      );
    }

    if (count == 0) return Center(child: Text(context.l10n.noChaptersFound));
    return ListView.builder(
      controller: controller,
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: count,
      itemBuilder: itemBuilder,
    );
  }
}

/// Grows the chapter list out of the chapter button under it, with the
/// slight overshoot of a Liquid Glass menu, and folds it back on close.
///
/// The first frame of the panel builds the native glass and the list, which
/// can take longer than the route's own animation, so the opening runs on its
/// own clock from the frame after the panel first shows. Closing follows the
/// route.
class _GrowFromChapterButton extends StatefulWidget {
  const _GrowFromChapterButton({required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  State<_GrowFromChapterButton> createState() => _GrowFromChapterButtonState();
}

class _GrowFromChapterButtonState extends State<_GrowFromChapterButton>
    with SingleTickerProviderStateMixin {
  late final _open = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_open.forward());
    });
  }

  @override
  void dispose() {
    _open.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final route = widget.animation;
    return AnimatedBuilder(
      animation: Listenable.merge([_open, route]),
      // The chapter button is about 174 by 48 points.
      builder: (context, child) {
        final closing =
            route.status == AnimationStatus.reverse ||
            route.status == AnimationStatus.dismissed;
        final grow = closing
            ? Curves.easeInCubic.transform(route.value)
            : const Cubic(.2, 1.25, .4, 1).transform(_open.value);
        final shown = closing
            ? Curves.easeIn.transform(((route.value - .4) / .6).clamp(0.0, 1.0))
            : Curves.easeOut.transform((_open.value / .25).clamp(0.0, 1.0));
        return Opacity(
          opacity: shown,
          child: Transform(
            alignment: Alignment.topCenter,
            transform: Matrix4.diagonal3Values(
              lerpDouble(.6, 1, grow)!,
              lerpDouble(.12, 1, grow)!,
              1,
            ),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// Fades the chapter names in once the glass has grown, and out first when
/// it folds away.
class _ChapterListReveal extends StatefulWidget {
  const _ChapterListReveal({required this.closing, required this.child});

  /// The route's animation, used while the panel closes.
  final Animation<double> closing;
  final Widget child;

  @override
  State<_ChapterListReveal> createState() => _ChapterListRevealState();
}

class _ChapterListRevealState extends State<_ChapterListReveal>
    with SingleTickerProviderStateMixin {
  late final _show = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 120));
      if (mounted) unawaited(_show.forward());
    });
  }

  @override
  void dispose() {
    _show.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([_show, widget.closing]),
    builder: (context, child) {
      final closing = widget.closing.status == AnimationStatus.reverse;
      return Opacity(
        opacity: closing
            ? widget.closing.value
            : Curves.easeOut.transform(_show.value),
        child: child,
      );
    },
    child: widget.child,
  );
}
