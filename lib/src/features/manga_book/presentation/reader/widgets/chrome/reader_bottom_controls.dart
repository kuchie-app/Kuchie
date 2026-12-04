// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:ui';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/cupertino.dart' show CupertinoSlider;
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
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
import '../../../../../../utils/theme/brand.dart';
import '../../../../../../utils/theme/reader_overlay_colors.dart';
import '../../../../../../widgets/app_bottom_sheet.dart';
import '../../../../../../widgets/in_app_web_view.dart';
import '../../../../../../widgets/ios/apple_glass_capability.dart';
import '../../../../../../widgets/ios/apple_glass_surface.dart';
import '../../../../../../widgets/ios/apple_glass_toolbar.dart';
import '../../../../../../widgets/popup_widgets/app_dialog.dart';
import '../../../../../../widgets/popup_widgets/radio_list_popup.dart';
import '../../../../../settings/presentation/reader/widgets/reader_general_prefs/reader_general_prefs.dart';
import '../../../../../settings/presentation/reader/widgets/reader_orientation/reader_orientation.dart';
import '../../../../../settings/presentation/reader/widgets/reader_padding_slider/reader_padding_slider.dart';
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
import '../../controller/auto_scroll_controller.dart';
import '../../controller/reader_settings_model.dart';
import '../../utils/reader_mode_kind.dart';
import '../brand_page_seekbar.dart';
import '../reader_mode/infinity_continuous/measure_size.dart';
import 'apple_glass_reader_slider.dart';
import 'chrome_extents.dart';
import 'reader_bookmark_button.dart';
import 'reader_chapter_link.dart';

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
    this.floating = false,
  });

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
    }) => showAppDialog<void>(
      context: context,
      builder: (dialog) => RadioListPopup<T>(
        title: button.toLocale(context),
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
            chapterId: chapter.id,
            fallbackIsBookmarked: chapter.user.isBookmarked,
          );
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
        case ReaderToolbarButton.tapZones:
          return action(
            button,
            onPressed: () => showAppBottomSheet<void>(
              context: context,
              builder: (_) => ReaderTapZonesSheet(longStrip: !paged),
            ),
          );
        case ReaderToolbarButton.sidePadding:
          return action(
            button,
            onPressed: () => showAppBottomSheet<void>(
              context: context,
              builder: (sheet) => SafeArea(
                top: false,
                child: ReaderSidePaddingSlider(
                  longStrip: !paged,
                  landscape: sheet.isLandscape,
                ),
              ),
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

    final style =
        ref.watch(readerToolbarStyleKeyProvider) ??
        DBKeys.readerToolbarStyle.initial;
    final buttons = switch (style) {
      ReaderToolbarStyle.custom => ref.watch(customReaderToolbarProvider),
      ReaderToolbarStyle.classic => classicReaderToolbar(
        floating: floating,
        paged: paged,
        doublePages: doublePages,
      ),
      ReaderToolbarStyle.compact => const [
        ReaderToolbarButton.bookmark,
        ReaderToolbarButton.settings,
      ],
    };
    final row = [
      for (final button in buttons)
        if (!button.besideSeekBar) actionFor(button),
    ];
    final compact = style == ReaderToolbarStyle.compact && useBottomSeekBar;
    // Previous sits on the side where the bar starts.
    final (leading, trailing) = reverseSeekBar
        ? (ReaderToolbarButton.nextChapter, ReaderToolbarButton.previousChapter)
        : (
            ReaderToolbarButton.previousChapter,
            ReaderToolbarButton.nextChapter,
          );
    AppleGlassToolbarAction? beside(ReaderToolbarButton button) =>
        buttons.contains(button) ? actionFor(button) : null;

    return ReaderBottomDock(
      currentIndex: currentIndex,
      pageCount: totalPageCount ?? chapterPages.chapter.pageCount,
      useBottomSeekBar: useBottomSeekBar,
      floating: floating,
      reverseSeekBar: reverseSeekBar,
      onChanged: onChanged,
      leading: compact ? row.first : beside(leading),
      trailing: compact ? row.last : beside(trailing),
      actions: compact ? const [] : row,
    );
  }
}

class ReaderBottomDock extends ConsumerWidget {
  const ReaderBottomDock({
    super.key,
    required this.currentIndex,
    required this.pageCount,
    required this.useBottomSeekBar,
    required this.floating,
    required this.reverseSeekBar,
    required this.onChanged,
    required this.leading,
    required this.trailing,
    required this.actions,
  });

  final int currentIndex;
  final int pageCount;
  final bool useBottomSeekBar;
  final bool floating;
  final bool reverseSeekBar;
  final ValueChanged<int> onChanged;

  /// Buttons at the ends of the seek bar; null leaves the bar more room.
  final AppleGlassToolbarAction? leading;
  final AppleGlassToolbarAction? trailing;

  /// The row of buttons; empty hides it.
  final List<AppleGlassToolbarAction> actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final systemBottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final navSurface = readerNavSurface(context.theme.colorScheme);
    Widget end(AppleGlassToolbarAction action) => AppleGlassToolbarButton(
      id: action.id,
      symbol: action.symbol,
      label: action.label,
      color: action.color,
      onPressed: action.onPressed,
      dark: floating ? true : null,
      fallback: Card(
        shape: const CircleBorder(),
        elevation: 0,
        color: navSurface,
        child: IconButton(
          tooltip: action.label,
          color: action.color,
          onPressed: action.onPressed,
          icon: Icon(action.fallbackIcon),
        ),
      ),
    );
    final seekRow = Row(
      textDirection: TextDirection.ltr,
      children: [
        if (leading case final action?) end(action),
        Expanded(
          child: floating
              ? Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: AppleGlassReaderSlider(
                    currentIndex: currentIndex,
                    pageCount: pageCount,
                    reversed: reverseSeekBar,
                    onChanged: onChanged,
                    fallback: _FloatingPageSeekBar(
                      currentIndex: currentIndex,
                      pageCount: pageCount,
                      reversed: reverseSeekBar,
                      onChanged: onChanged,
                    ),
                  ),
                )
              : BrandPageSeekBar(
                  currentValue: currentIndex,
                  maxValue: pageCount,
                  onChanged: onChanged,
                  inverted: reverseSeekBar,
                  capsuleColor: navSurface,
                ),
        ),
        if (trailing case final action?) end(action),
      ],
    );

    final Widget dock;
    if (floating) {
      dock = Padding(
        padding: EdgeInsets.fromLTRB(8, 0, 8, systemBottomInset + 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (actions.isNotEmpty) _FloatingActionRow(actions: actions),
            if (useBottomSeekBar) ...[
              if (actions.isNotEmpty) const Gap(6),
              seekRow,
            ],
          ],
        ),
      );
    } else {
      dock = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (useBottomSeekBar) ...[seekRow, const Gap(8)],
          if (actions.isEmpty)
            Gap(systemBottomInset)
          else
            Card(
              color: navSurface,
              elevation: 0,
              shape: const RoundedRectangleBorder(),
              margin: EdgeInsets.zero,
              child: Padding(
                padding:
                    KEdgeInsets.h16.size +
                    EdgeInsets.only(bottom: systemBottomInset),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (final action in actions)
                      IconButton(
                        icon: Icon(action.fallbackIcon),
                        tooltip: action.label,
                        color: action.color,
                        onPressed: action.onPressed,
                      ),
                  ],
                ),
              ),
            ),
        ],
      );
    }

    return MeasureSize(
      onChange: (size) {
        if (!context.mounted) return;
        final current = ref.read(chromeExtentsProvider);
        final next = ChromeExtents(
          topInset: current.topInset,
          bottomInset: size.height,
        );
        ref.read(chromeExtentsProvider.notifier).update(next);
      },
      child: ExcludeFocus(child: dock),
    );
  }
}

/// The first and last buttons at the edges, under the thumbs, and the others
/// joined in one capsule between them.
class _FloatingActionRow extends StatelessWidget {
  const _FloatingActionRow({required this.actions});

  final List<AppleGlassToolbarAction> actions;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: actions.length == 1
        ? MainAxisAlignment.end
        : MainAxisAlignment.spaceBetween,
    children: [
      if (actions.length > 1)
        AppleGlassToolbar(dark: true, actions: [actions.first]),
      if (actions.length > 2)
        AppleGlassToolbar(
          dark: true,
          joined: true,
          actions: actions.sublist(1, actions.length - 1),
        ),
      AppleGlassToolbar(dark: true, actions: [actions.last]),
    ],
  );
}

class _FloatingPageSeekBar extends StatelessWidget {
  const _FloatingPageSeekBar({
    required this.currentIndex,
    required this.pageCount,
    required this.reversed,
    required this.onChanged,
  });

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
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          color: ReaderOverlayColors.seekBarSurface,
          child: Row(
            textDirection: TextDirection.ltr,
            children: [
              Text('${reversed ? pageCount : current + 1}', style: numberStyle),
              Expanded(
                child: Semantics(
                  label: context.l10n.page(current + 1),
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: CupertinoSlider(
                      value: position.toDouble(),
                      max: (lastIndex > 0 ? lastIndex : 1).toDouble(),
                      activeColor: ReaderOverlayColors.seekBarAccent,
                      onChanged: lastIndex == 0
                          ? null
                          : (value) {
                              final index = value.round();
                              onChanged(reversed ? lastIndex - index : index);
                            },
                    ),
                  ),
                ),
              ),
              Text('${reversed ? current + 1 : pageCount}', style: numberStyle),
            ],
          ),
        ),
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
          mangaId: mangaId,
          readerContext: readerContext,
          scrollController: scrollController,
          transVertical: transVertical,
          floating: floating,
          refreshChapters: () async {
            final reload = ref.refresh(
              mangaChapterListProvider(mangaId: mangaId).future,
            );
            await reload;
          },
        ),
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

Future<T?> showFloatingReaderChapterPicker<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  final glass = supportsAppleGlass(context);
  final dim = context.reduceMotion
      ? Duration.zero
      : const Duration(milliseconds: 180);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.transparent,
    transitionDuration: dim,
    transitionBuilder: (context, animation, _, child) => FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
      child: child,
    ),
    pageBuilder: (context, _, _) => SafeArea(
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
              child: Theme(
                data: ThemeData.dark(useMaterial3: true),
                child: glass
                    ? AppleGlassSurface(
                        child: Material(
                          color: ReaderOverlayColors.chapterPickerGlassTint,
                          borderRadius: BorderRadius.circular(
                            AppleGlassSurface.radius,
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: builder(context),
                        ),
                      )
                    : ClipRRect(
                        borderRadius: BorderRadius.circular(30),
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                          child: Material(
                            color: ReaderOverlayColors.chapterPickerSurface,
                            child: builder(context),
                          ),
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _ReaderChapterSheet extends StatelessWidget {
  const _ReaderChapterSheet({
    required this.chapters,
    required this.currentChapterId,
    required this.mangaId,
    required this.readerContext,
    required this.scrollController,
    required this.transVertical,
    required this.refreshChapters,
    required this.floating,
  });

  final List<ChapterDto> chapters;
  final int currentChapterId;
  final int mangaId;
  final BuildContext readerContext;
  final ScrollController? scrollController;
  final bool transVertical;
  final Future<void> Function() refreshChapters;
  final bool floating;

  @override
  Widget build(BuildContext context) {
    Widget chapterRow(BuildContext context, int index) {
      final chapter = chapters[index];
      final isCurrent = chapter.id == currentChapterId;
      final lastPageRead = chapter.user.lastPageRead.getValueOnNullOrNegative();
      final scanlator = chapter.scanlator.isNotBlank
          ? chapter.scanlator!
          : context.l10n.unknownScanlator;
      final trailing = IconButtonTheme(
        data: IconButtonThemeData(
          style: ButtonStyle(
            minimumSize: const WidgetStatePropertyAll(Size.square(36)),
            fixedSize: const WidgetStatePropertyAll(Size.square(36)),
            padding: const WidgetStatePropertyAll(EdgeInsets.zero),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
        child: SizedBox(
          width: 80,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              DownloadStatusIcon(
                updateData: refreshChapters,
                chapter: chapter,
                mangaId: mangaId,
                isDownloaded: chapter.user.isDownloaded.ifNull(),
              ),
            ],
          ),
        ),
      );
      void openChapter() {
        Navigator.of(context).pop();
        if (isCurrent) return;
        if (!readerContext.mounted) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!readerContext.mounted) return;
          ReaderRoute(
            mangaId: mangaId,
            chapterId: chapter.id,
            readerScanlatorGroup: scanlatorGroupOf(chapter),
            showReaderLayoutAnimation: true,
            transVertical: transVertical,
          ).pushReplacement(readerContext);
        });
      }

      return ReaderChapterPickerRow(
        title: chapter.name,
        subtitle: [
          scanlator,
          if (lastPageRead > 0) context.l10n.page(lastPageRead + 1),
        ].join(' • '),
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
                    child: Padding(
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
