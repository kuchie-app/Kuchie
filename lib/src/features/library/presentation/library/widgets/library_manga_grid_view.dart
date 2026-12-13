// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:math';

import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../constants/app_sizes.dart';
import '../../../../../constants/db_keys.dart';
import '../../../../../constants/enum.dart';
import '../../../../../global_providers/global_providers.dart';
import '../../../../../routes/router_config.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../../../widgets/fast_scroller.dart';
import '../../../../../widgets/ios/apple_glass_capability.dart';
import '../../../../../widgets/manga_cover/grid/manga_cover_grid_tile.dart';
import '../../../../../widgets/manga_cover/list/manga_cover_descriptive_list_tile.dart';
import '../../../../../widgets/manga_cover/list/manga_cover_list_tile.dart';
import '../../../../../widgets/manga_cover/providers/manga_cover_providers.dart';
import '../../../../../widgets/scroll_bottom_inset.dart';
import '../../../../local_collection/data/local_library_bridge.dart';
import '../../../../manga_book/domain/manga/manga_model.dart';
import '../../../../manga_book/presentation/manga_details/controller/resume_chapter.dart';
import '../../../../settings/presentation/appearance/widgets/grid_cover_width_slider/grid_cover_width_slider.dart';
import '../controller/library_controller.dart';

/// Leave a gap below the category track at rest and let covers scroll behind
/// it; [inset] also clears a see-through title bar above the track.
class LibraryCoverInset extends InheritedWidget {
  const LibraryCoverInset({super.key, this.inset = 52, required super.child});

  final double inset;

  static double paddingOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LibraryCoverInset>()?.inset ??
      0;

  @override
  bool updateShouldNotify(LibraryCoverInset oldWidget) =>
      oldWidget.inset != inset;
}

/// Columns when the reader picked none: cards about 190 wide, so two on any
/// iPhone and more on wider screens, with titles that stay easy to read.
int iosAutoColumns(double width) => max(2, (width / 190).floor());

class LibraryMangaGridView extends StatelessWidget {
  const LibraryMangaGridView({
    super.key,
    required this.items,
    required this.onOpen,
    this.onLongPress,
    this.selection = const {},
    this.selecting = false,
    this.linkLocationFor,
  });

  final List<MangaDto> items;
  final void Function(MangaDto manga) onOpen;
  final void Function(MangaDto manga)? onLongPress;

  final Set<int> selection;

  /// Whether a tap picks, also while nothing is picked yet.
  final bool selecting;

  final String? Function(MangaDto manga)? linkLocationFor;

  @override
  Widget build(BuildContext context) {
    final coverInset = LibraryCoverInset.paddingOf(context);
    // The inset already reaches below the title bar and category track.
    return FastScroller(
      top: coverInset > 0 ? coverInset : null,
      child: CustomScrollView(
        slivers: [
          if (coverInset > 0)
            SliverToBoxAdapter(child: SizedBox(height: coverInset)),
          LibraryMangaSliver(
            items: items,
            onOpen: onOpen,
            onLongPress: onLongPress,
            selection: selection,
            selecting: selecting,
            linkLocationFor: linkLocationFor,
          ),
          const SliverBottomInset(),
        ],
      ),
    );
  }
}

/// Slivers keep grouped sections lazy; shrink-wrapped inner viewports would build every tile.
class LibraryMangaSliver extends ConsumerWidget {
  const LibraryMangaSliver({
    super.key,
    required this.items,
    required this.onOpen,
    this.onLongPress,
    this.selection = const {},
    this.selecting = false,
    this.linkLocationFor,
  });

  final List<MangaDto> items;
  final void Function(MangaDto manga) onOpen;
  final void Function(MangaDto manga)? onLongPress;

  final Set<int> selection;

  /// Whether a tap picks, also while nothing is picked yet.
  final bool selecting;

  final String? Function(MangaDto manga)? linkLocationFor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Unset (a fresh install) is the library's default, Compact grid, the
    // same one the Display mode setting shows as chosen.
    final displayMode =
        ref.watch(libraryDisplayModeProvider) ??
        DBKeys.libraryDisplayMode.initial;
    // Local mode draws this iPhone's covers rather than the server's.
    final local = ref.watch(localLibraryActiveProvider)
        ? ref.watch(localLibraryCoversProvider)
        : null;
    ImageProvider? coverOf(MangaDto manga) => local?.of(manga.id);
    ImageProvider? fallbackCoverOf(MangaDto manga) =>
        local?.fallbackOf(manga.id);
    final gridStyle =
        ref.watch(libraryGridStyleKeyProvider) ?? LibraryGridStyle.uniform;
    final outlineOnCovers = ref.watch(outlineOnCoversProvider).ifNull(false);
    final limitTitleLines = ref.watch(limitTitleLinesProvider).ifNull(true);
    final listScale =
        ref.watch(libraryListScaleProvider) ?? DBKeys.listScale.initial;
    final gridWidth =
        ref.watch(gridMinWidthProvider) ??
        DBKeys.gridMangaCoverMinWidth.initial;
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final iosCoverGrid = supportsAppleGlass(context);
    final fixedCols =
        (isLandscape
            ? ref.watch(libraryLandscapeColumnsProvider)
            : ref.watch(libraryPortraitColumnsProvider)) ??
        0;
    final columns =
        iosCoverGrid &&
            fixedCols == 0 &&
            !ref
                .watch(sharedPreferencesProvider)
                .containsKey(DBKeys.gridMangaCoverMinWidth.name)
        ? context.isLandscapePhone
              // Smaller covers, so a whole row fits the short screen.
              ? (context.width / 160).floor()
              : iosAutoColumns(context.width)
        : fixedCols;
    final spacing = iosCoverGrid ? kCoverGridGap : 2.0;

    final showContinueReading = ref
        .watch(showContinueReadingButtonProvider)
        .ifNull(false);
    final selecting = this.selecting || selection.isNotEmpty;
    VoidCallback? continueReadingFor(MangaDto manga) {
      if (!showContinueReading || selecting) return null;
      final chapter = manga.user.firstUnreadChapter;
      if (chapter == null) return null;
      return () {
        unawaited(() async {
          // Warm chapters before opening so the reader has real data.
          final resume = await loadResumeChapter(
            ref,
            manga.id,
            fallback: chapter.id,
          );
          if (!context.mounted) return;
          unawaited(
            ReaderRoute(
              mangaId: resume.mangaId,
              chapterId: resume.chapterId,
            ).push(context),
          );
        }());
      };
    }

    SliverGridDelegate uniformDelegate({required bool titleBelow}) {
      if (!iosCoverGrid) {
        return mangaCoverUniformGridDelegate(
          gridWidth,
          columns,
          titleBelow: titleBelow,
        );
      }
      final titleExtent = titleBelow ? kGridTitleExtent : 0.0;
      return columns > 0
          ? MangaCoverFixedCountGridDelegate(
              crossAxisCount: columns,
              crossAxisSpacing: spacing,
              mainAxisSpacing: spacing,
              titleExtent: titleExtent,
              coverInset: 0,
              aspectRatio: kCoverGridAspectRatio,
            )
          : MangaCoverGridDelegate(
              minCrossAxisExtent: gridWidth,
              crossAxisSpacing: spacing,
              mainAxisSpacing: spacing,
              titleExtent: titleExtent,
              coverInset: 0,
              aspectRatio: kCoverGridAspectRatio,
            );
    }

    SliverSimpleGridDelegate freeformDelegate() => columns > 0
        ? SliverSimpleGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
          )
        : MangaCoverSimpleGridDelegate(minCrossAxisExtent: gridWidth);

    // Precompute indices to preserve child state without O(n²) reorder lookups.
    final idToIndex = {for (var i = 0; i < items.length; i++) items[i].id: i};
    int? findChildIndex(Key key) => idToIndex[(key as ValueKey<int>).value];

    // Masonry cannot relocate children with null offsets; re-key when item order changes.
    Key masonryOrderKey() => ValueKey(Object.hashAll(items.map((m) => m.id)));

    Widget grid({bool titleBelow = false, bool showTitle = true}) {
      Widget tile(BuildContext context, int index) {
        final manga = items[index];
        return MangaCoverGridTile(
          key: ValueKey<int>(manga.id),
          manga: manga,
          coverImage: coverOf(manga),
          fallbackCoverImage: fallbackCoverOf(manga),
          selected: selection.contains(manga.id),
          linkLocation:
              linkLocationFor?.call(manga) ??
              MangaRoute(mangaId: manga.id).location,
          onPressed: () => onOpen(manga),
          onLongPress: onLongPress == null ? null : () => onLongPress!(manga),
          onContinueReading: continueReadingFor(manga),
          showCountBadges: true,
          showTitle: showTitle,
          titleBelow: titleBelow,
          showDarkOverlay: false,
          gridStyle: gridStyle,
          outlineOnCovers: outlineOnCovers,
          limitTitleLines: limitTitleLines,
          borderRadius: iosCoverGrid
              ? const BorderRadius.all(Radius.circular(kCoverGridRadius))
              : null,
          cardMargin: iosCoverGrid ? EdgeInsets.zero : null,
        );
      }

      final Widget sliver = switch (gridStyle) {
        LibraryGridStyle.uniform => SliverGrid(
          gridDelegate: uniformDelegate(titleBelow: titleBelow),
          delegate: SliverChildBuilderDelegate(
            tile,
            childCount: items.length,
            findChildIndexCallback: findChildIndex,
          ),
        ),
        LibraryGridStyle.nonUniform => SliverAlignedGrid(
          gridDelegate: freeformDelegate(),
          itemCount: items.length,
          itemBuilder: tile,
          mainAxisSpacing: spacing,
          crossAxisSpacing: spacing,
        ),
        LibraryGridStyle.staggered => SliverMasonryGrid(
          key: masonryOrderKey(),
          gridDelegate: freeformDelegate(),
          delegate: SliverChildBuilderDelegate(tile, childCount: items.length),
          mainAxisSpacing: spacing,
          crossAxisSpacing: spacing,
        ),
      };
      // The page pads 8 on each side; covers sit kCoverGridEdge from it.
      return iosCoverGrid && !context.usesDesktopShell
          ? SliverPadding(
              padding: const EdgeInsets.symmetric(
                horizontal: kCoverGridEdge - 8,
              ),
              sliver: sliver,
            )
          : sliver;
    }

    Widget scaled(Widget child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: _listTextScaler(context, listScale)),
      child: child,
    );

    // Row extents 96/176 are calibrated at scale 1.0.
    final rowScale =
        listScale * (MediaQuery.textScalerOf(context).scale(14) / 14);

    // Uncapped titles and descriptive content require variable row heights.
    Widget listSliver({
      required double extent,
      required NullableIndexedWidgetBuilder builder,
      bool fixedExtent = true,
    }) {
      final delegate = SliverChildBuilderDelegate(
        builder,
        childCount: items.length,
        findChildIndexCallback: findChildIndex,
      );
      return fixedExtent && limitTitleLines
          ? SliverFixedExtentList(itemExtent: extent, delegate: delegate)
          : SliverList(delegate: delegate);
    }

    final sliver = switch (displayMode) {
      DisplayMode.list => listSliver(
        extent: 96 * rowScale,
        builder: (context, index) => scaled(
          MangaCoverListTile(
            key: ValueKey<int>(items[index].id),
            manga: items[index],
            coverImage: coverOf(items[index]),
            fallbackCoverImage: fallbackCoverOf(items[index]),
            selected: selection.contains(items[index].id),
            linkLocation:
                linkLocationFor?.call(items[index]) ??
                MangaRoute(mangaId: items[index].id).location,
            onPressed: () => onOpen(items[index]),
            onLongPress: onLongPress == null
                ? null
                : () => onLongPress!(items[index]),
            onContinueReading: continueReadingFor(items[index]),
            showCountBadges: true,
            scale: listScale,
            limitTitleLines: limitTitleLines,
          ),
        ),
      ),
      DisplayMode.descriptiveList => listSliver(
        extent: 176 * rowScale,
        fixedExtent: false,
        builder: (context, index) => scaled(
          MangaCoverDescriptiveListTile(
            key: ValueKey<int>(items[index].id),
            manga: items[index],
            coverImage: coverOf(items[index]),
            fallbackCoverImage: fallbackCoverOf(items[index]),
            selected: selection.contains(items[index].id),
            linkLocation:
                linkLocationFor?.call(items[index]) ??
                MangaRoute(mangaId: items[index].id).location,
            onPressed: () => onOpen(items[index]),
            onLongPress: onLongPress == null
                ? null
                : () => onLongPress!(items[index]),
            onContinueReading: continueReadingFor(items[index]),
            showBadges: true,
            outlineOnCovers: outlineOnCovers,
            scale: listScale,
            titleMaxLines: limitTitleLines ? 2 : null,
          ),
        ),
      ),
      DisplayMode.grid => grid(),
      DisplayMode.comfortableGrid => grid(titleBelow: true),
      DisplayMode.coverOnly => grid(showTitle: false),
    };
    final rowBleed = switch (displayMode) {
      DisplayMode.list => kListTilePadding,
      DisplayMode.descriptiveList =>
        kListTilePadding + kMangaCoverCardInset / 2,
      _ => null,
    };
    return rowBleed == null
        ? DesktopSliverBleed.coverGrid(sliver: sliver)
        : DesktopSliverBleed(start: rowBleed, sliver: sliver);
  }
}

/// Composes list scale with platform text scale, linearized at 14sp because TextScaler has no compose.
TextScaler _listTextScaler(BuildContext context, double scale) {
  final platform = MediaQuery.textScalerOf(context).scale(14) / 14;
  return TextScaler.linear(platform * scale);
}
