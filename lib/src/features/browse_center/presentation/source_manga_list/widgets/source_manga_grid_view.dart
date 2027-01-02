// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../constants/app_sizes.dart';
import '../../../../../constants/db_keys.dart';
import '../../../../../routes/router_config.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/misc/app_utils.dart';
import '../../../../../utils/misc/readable_error.dart';
import '../../../../../utils/webui_meta/webui_settings.dart';
import '../../../../../widgets/custom_circular_progress_indicator.dart';
import '../../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../../../widgets/emoticons.dart';
import '../../../../../widgets/fast_scroller.dart';
import '../../../../../widgets/inline_retry_row.dart';
import '../../../../../widgets/ios/apple_glass_capability.dart';
import '../../../../../widgets/kuchie_character_motion.dart';
import '../../../../../widgets/manga_cover/grid/cover_grid_columns.dart';
import '../../../../../widgets/manga_cover/grid/manga_cover_grid_tile.dart';
import '../../../../../widgets/manga_cover/keeps_manga_place.dart';
import '../../../../../widgets/paging_footer.dart';
import '../../../../../widgets/settling_loading_view.dart';
import '../../../../local_collection/presentation/local_ui.dart';
import '../../../../manga_book/domain/manga/manga_model.dart';
import '../../../../settings/presentation/appearance/widgets/grid_cover_width_slider/grid_cover_width_slider.dart';
import '../../../domain/source/source_model.dart';
import '../controller/source_manga_controller.dart';
import 'desktop_source_cover_tile.dart';

class SourceMangaGridView extends ConsumerWidget {
  const SourceMangaGridView({
    super.key,
    required this.controller,
    required this.sourceId,
    required this.sourceType,
    required this.selectedIds,
    required this.selecting,
    required this.onToggleSelection,
    required this.onAddToLibrary,
    required this.onOpen,
    this.addEnabled = true,
    this.source,
    this.topPadding = 0,
  });
  final PagingController<int, MangaDto> controller;
  final SourceDto? source;
  final String sourceId;
  final SourceType sourceType;
  final Set<int> selectedIds;
  final bool selecting;
  final void Function(int mangaId) onToggleSelection;
  final void Function(MangaDto manga) onAddToLibrary;

  /// Opens the series page; the list shows library changes made there.
  final void Function(MangaDto manga) onOpen;
  final bool addEnabled;
  final double topPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final glassGrid =
        supportsAppleGlass(context) &&
        MediaQuery.orientationOf(context) == Orientation.portrait;
    final gridWidth = ref.watch(gridMinWidthProvider);
    // The Library's Items per row, so a source's page matches the Library.
    final columns = coverGridColumns(context, ref);
    final view = PagingListener(
      controller: controller,
      builder: (context, state, fetchNextPage) => PagedGridView(
        state: state.copyWith(
          pages: state.pages
              ?.map(
                (page) => visibleSourceMangas(
                  page,
                  hideLibraryEntries: ref.watch(
                    webUiBoolProvider('hideLibraryEntries'),
                  ),
                ),
              )
              .toList(),
        ),
        fetchNextPage: fetchNextPage,
        showNewPageErrorIndicatorAsGridChild: false,
        builderDelegate: PagedChildBuilderDelegate<MangaDto>(
          firstPageProgressIndicatorBuilder: (context) => SettlingLoadingView(
            waitingFor: localText(
              context,
              'Getting the extension ready…',
              'Menyiapkan ekstensi…',
            ),
          ),
          newPageProgressIndicatorBuilder: (context) => PagingFooter(
            loading: state.isLoading,
            child: const CenterKuchieShimmerIndicator(),
          ),
          newPageErrorIndicatorBuilder: (context) => InlineRetryRow(
            message: readableError(context, state.error),
            onRetry: fetchNextPage,
          ),
          firstPageErrorIndicatorBuilder: (context) => Emoticons(
            illustration: KuchieCharacterPhase.fetchFailed,
            title: readableError(context, state.error),
            button: TextButton(
              onPressed: () => controller.refresh(),
              child: Text(context.l10n.retry),
            ),
          ),
          noItemsFoundIndicatorBuilder: (context) => Emoticons(
            illustration: sourceType == SourceType.SEARCH
                ? KuchieCharacterPhase.noResults
                : KuchieCharacterPhase.empty,
            title: context.l10n.noMangaFound,
            button: TextButton(
              onPressed: () => controller.refresh(),
              child: Text(context.l10n.refresh),
            ),
          ),
          itemBuilder: (context, item, index) {
            final tile = MangaCoverGridTile(
              manga: item,
              borderRadius: glassGrid
                  ? const BorderRadius.all(Radius.circular(kCoverGridRadius))
                  : null,
              cardMargin: glassGrid ? EdgeInsets.zero : null,
              selected: selectedIds.contains(item.id),
              showDarkOverlay: item.user.inLibrary.ifNull(),
              linkLocation: MangaRoute(mangaId: item.id).location,
              onLongPress: () => onToggleSelection(item.id),
              onPressed: () =>
                  selecting ||
                      (context.usesDesktopShell &&
                          AppUtils.isMultiSelectPressed())
                  ? onToggleSelection(item.id)
                  : onOpen(item),
            );
            if (!context.usesDesktopShell) {
              return tile;
            }
            return DesktopSourceCoverTile(
              manga: item,
              selecting: selecting,
              onToggleSelection: () => onToggleSelection(item.id),
              onAddToLibrary: onAddToLibrary,
              addEnabled: addEnabled,
              child: tile,
            );
          },
        ),
        padding: glassGrid || topPadding > 0
            ? EdgeInsets.fromLTRB(
                glassGrid ? kCoverGridEdge : 0,
                topPadding,
                glassGrid ? kCoverGridEdge : 0,
                MediaQuery.paddingOf(context).bottom,
              )
            : null,
        gridDelegate: !glassGrid
            ? mangaCoverUniformGridDelegate(gridWidth, columns)
            : columns > 0
            ? MangaCoverFixedCountGridDelegate(
                crossAxisCount: columns,
                crossAxisSpacing: kCoverGridGap,
                mainAxisSpacing: kCoverGridGap,
                coverInset: 0,
                aspectRatio: kCoverGridAspectRatio,
              )
            : MangaCoverGridDelegate(
                minCrossAxisExtent:
                    gridWidth ?? DBKeys.gridMangaCoverMinWidth.initial,
                crossAxisSpacing: kCoverGridGap,
                mainAxisSpacing: kCoverGridGap,
                coverInset: 0,
                aspectRatio: kCoverGridAspectRatio,
              ),
      ),
    );
    final scroller = FastScroller(
      // Below the filter bar that stays pinned once the title collapses.
      topInset: topPadding > 0 ? kSourceFastScrollTopInset : 0,
      child: view,
    );
    // Outermost: a phone on its side has the bleed around its list.
    return KeepsMangaPlace(
      items: () => [...?controller.value.pages?.expand((page) => page)],
      inset: topPadding,
      child: glassGrid
          ? scroller
          : DesktopBoxBleed(start: kMangaCoverCardInset / 2, child: scroller),
    );
  }
}
