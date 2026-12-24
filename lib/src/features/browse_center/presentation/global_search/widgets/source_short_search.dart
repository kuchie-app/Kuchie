// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../constants/app_sizes.dart';
import '../../../../../routes/router_config.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../widgets/cover_row_section.dart';
import '../../../../../widgets/custom_circular_progress_indicator.dart';
import '../../../../../widgets/manga_cover/grid/manga_cover_grid_tile.dart';
import '../../../../../widgets/settling_loading_view.dart';
import '../../../../manga_book/domain/manga/manga_model.dart';
import '../../../../manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import '../../../domain/source/source_model.dart';
import '../controller/source_quick_search_controller.dart';

class SourceShortSearch extends ConsumerWidget {
  const SourceShortSearch({
    super.key,
    required this.source,
    required this.mangaList,
    this.query,
  });
  final SourceDto source;
  final AsyncValue<List<MangaDto>> mangaList;
  final String? query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget section({
      int? itemCount,
      IndexedWidgetBuilder? itemBuilder,
      Widget? child,
    }) => CoverRowSection(
      title: source.displayName,
      onSeeAll: () => GlobalSearchSourceRoute(
        sourceId: source.id,
        query: query,
      ).push(context),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      height: mangaCoverBoxHeight(kShortSearchCoverWidth),
      itemCount: itemCount,
      itemBuilder: itemBuilder,
      child: child,
    );
    void retry() => ref.invalidate(
      sourceQuickSearchMangaListProvider(source.id, query: query),
    );
    Widget loading() => section(
      child: SizedBox(
        height: mangaCoverBoxHeight(kShortSearchCoverWidth),
        child: const Center(
          child: SizedBox.square(
            dimension: 48,
            child: KuchieShimmerIndicator(),
          ),
        ),
      ),
    );
    return mangaList.when(
      data: (data) => data.isEmpty
          ? section(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(context.l10n.noResultFound),
              ),
            )
          : section(
              itemCount: data.length,
              itemBuilder: (context, index) {
                final manga = data[index];
                return SizedBox(
                  width: kShortSearchCoverWidth,
                  height: mangaCoverBoxHeight(kShortSearchCoverWidth),
                  child: _ShortSearchCover(manga: manga),
                );
              },
            ),
      error: (error, trace) => ErrorUnlessSyncing(
        error: error,
        trace: trace,
        onRetry: retry,
        loading: loading(),
        child: section(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Icon(
                  FluentIcons.error_circle_24_regular,
                  size: 20,
                  color: context.colorScheme.error,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    context.l10n.couldntReachSource(source.displayName),
                    style: TextStyle(
                      color: context.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(onPressed: retry, child: Text(context.l10n.retry)),
              ],
            ),
          ),
        ),
      ),
      loading: loading,
    );
  }
}

/// A result cover whose library mark follows changes made on its series page.
class _ShortSearchCover extends ConsumerStatefulWidget {
  const _ShortSearchCover({required this.manga});

  final MangaDto manga;

  @override
  ConsumerState<_ShortSearchCover> createState() => _ShortSearchCoverState();
}

class _ShortSearchCoverState extends ConsumerState<_ShortSearchCover> {
  bool? _inLibrary;

  @override
  void didUpdateWidget(_ShortSearchCover old) {
    super.didUpdateWidget(old);
    if (old.manga.id != widget.manga.id) _inLibrary = null;
  }

  Future<void> _open() async {
    final id = widget.manga.id;
    await MangaRoute(mangaId: id).push<void>(context);
    final details = mangaWithIdProvider(mangaId: id);
    if (!mounted || !ref.read(details.exists)) return;
    final inLibrary = ref.read(details).value?.user.inLibrary;
    if (inLibrary != null) setState(() => _inLibrary = inLibrary);
  }

  @override
  Widget build(BuildContext context) => MangaCoverGridTile(
    manga: widget.manga,
    showDarkOverlay: _inLibrary ?? widget.manga.user.inLibrary.ifNull(),
    linkLocation: MangaRoute(mangaId: widget.manga.id).location,
    onPressed: _open,
  );
}
