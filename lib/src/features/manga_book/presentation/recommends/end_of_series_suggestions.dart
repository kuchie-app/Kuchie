import 'dart:async';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../constants/app_sizes.dart';
import '../../../../routes/navigation.dart';
import '../../../../routes/router_config.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../widgets/server_image.dart';
import '../../../library/domain/duplicate_matcher.dart';
import '../../../local_collection/data/local_library_bridge.dart';
import '../../../offline/data/server_reachability.dart';
import '../../data/recommendations/recommendation_provider.dart';
import '../../data/recommendations/recommendation_repository.dart';
import '../../domain/manga/manga_model.dart';
import 'recommendation_card.dart';
import 'similar_manga_controller.dart';

/// Whether recommendations can be fetched now. Local mode asks the sites
/// itself, so the state of a server it does not use says nothing.
bool watchRecommendationsReachable(WidgetRef ref) =>
    ref.watch(localLibraryActiveProvider) ||
    (!ref.watch(serverUnreachableProvider) &&
        !ref.watch(viewOfflineNowProvider));

const double _spacing = 12;

/// What to read after the last available chapter of [manga]: similar series
/// from the same source, then recommendations from everywhere. Drawn on the
/// reader's own background in [foreground]. A list that finds nothing leaves
/// no trace.
class EndOfSeriesSuggestions extends HookConsumerWidget {
  const EndOfSeriesSuggestions({
    super.key,
    required this.manga,
    required this.foreground,
    this.rows = 2,
    this.sideBySide = false,
    this.onTouched,
  });

  final MangaDto manga;
  final Color foreground;

  /// Rows of covers in each list.
  final int rows;

  /// Places the lists next to each other, for a screen wider than tall.
  final bool sideBySide;

  /// Called as soon as a finger lands on something that can be tapped, for
  /// readers that would also turn the page.
  final VoidCallback? onTouched;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Results arrive site by site; the ones already shown keep their place.
    final shown = useMemoized(() => <String, Recommendation>{}, [manga.id]);
    if (!watchRecommendationsReachable(ref)) return const SizedBox.shrink();
    final similar = ref.watch(similarMangaProvider(manga.id));
    final elsewhere = ref.watch(mangaRecommendationsProvider(manga.id));
    for (final rec in elsewhere.value ?? const <Recommendation>[]) {
      shown.putIfAbsent(rec.sourceUrl ?? rec.title, () => rec);
    }
    final source = manga.source?.displayName;
    // Titles the first list already has come last in the second.
    final inSource = {
      for (final entry in similar.value?.mangas ?? const <MangaDto>[])
        normalizeTitle(entry.title),
    };
    bool repeated(Recommendation rec) =>
        inSource.contains(normalizeTitle(rec.title));
    final others = [
      ...shown.values.whereNot(repeated),
      ...shown.values.where(repeated),
    ];

    final lists = <Widget>[
      if (similar.isLoading || similar.value?.mangas.isNotEmpty == true)
        _SuggestionList(
          title: source == null || source.isEmpty
              ? context.l10n.similarElsewhere
              : similar.value?.related == false
              ? context.l10n.popularInSource(source)
              : context.l10n.similarInSource(source),
          foreground: foreground,
          rows: rows,
          onTouched: onTouched,
          count: similar.value?.mangas.length,
          itemBuilder: (context, index, width) {
            final entry = similar.value!.mangas[index];
            return SuggestionTile(
              title: entry.title,
              width: width,
              cover: ServerImage(
                imageUrl: entry.displayCoverUrl,
                coverVersion: entry.coverVersion,
                fit: BoxFit.cover,
                memCacheWidth: (width * MediaQuery.devicePixelRatioOf(context))
                    .round(),
              ),
              onTap: () => unawaited(
                pushDetailPage(context, MangaRoute(mangaId: entry.id).location),
              ),
            );
          },
        ),
      if (elsewhere.isLoading || others.isNotEmpty)
        _SuggestionList(
          title: context.l10n.similarElsewhere,
          foreground: foreground,
          rows: rows,
          onTouched: onTouched,
          onSeeAll: () => unawaited(
            pushDetailPage(
              context,
              RecommendsRoute(
                mangaId: manga.id,
                mangaTitle: manga.title,
              ).location,
            ),
          ),
          count: others.isEmpty ? null : others.length,
          itemBuilder: (context, index, width) =>
              RecommendationCard(rec: others[index], width: width),
        ),
    ];
    if (lists.isEmpty) return const SizedBox.shrink();
    final theme = context.theme;
    return Theme(
      data: theme.copyWith(
        textTheme: theme.textTheme.apply(
          bodyColor: foreground,
          displayColor: foreground,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: sideBySide && lists.length > 1
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: lists.first),
                  const Gap(24),
                  Expanded(child: lists.last),
                ],
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (index, list) in lists.indexed) ...[
                    if (index > 0) const Gap(20),
                    list,
                  ],
                ],
              ),
      ),
    );
  }
}

class _SuggestionList extends StatelessWidget {
  const _SuggestionList({
    required this.title,
    required this.foreground,
    required this.rows,
    required this.count,
    required this.itemBuilder,
    this.onSeeAll,
    this.onTouched,
  });

  final String title;
  final Color foreground;
  final int rows;

  /// Null while loading, which keeps the space the covers will take.
  final int? count;
  final Widget Function(BuildContext context, int index, double width)
  itemBuilder;
  final VoidCallback? onSeeAll;
  final VoidCallback? onTouched;

  Widget _touchable(Widget child) => onTouched == null
      ? child
      : Listener(onPointerDown: (_) => onTouched!(), child: child);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = (constraints.maxWidth / 130).floor().clamp(3, 6);
      final width = (constraints.maxWidth - _spacing * (columns - 1)) / columns;
      // Cover, gap and two lines of title, so a late cover moves nothing.
      final height =
          width * 1.5 + 6 + MediaQuery.textScalerOf(context).scale(34);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.textTheme.titleMedium,
                ),
              ),
              if (onSeeAll != null)
                _touchable(
                  TextButton(
                    onPressed: onSeeAll,
                    style: TextButton.styleFrom(foregroundColor: foreground),
                    child: Text(context.l10n.seriesSeeAll),
                  ),
                ),
            ],
          ),
          const Gap(8),
          Wrap(
            spacing: _spacing,
            runSpacing: 8,
            children: [
              for (
                var index = 0;
                index < math.min(count ?? columns * rows, columns * rows);
                index++
              )
                SizedBox(
                  width: width,
                  height: height,
                  child: count == null
                      ? Align(
                          alignment: Alignment.topCenter,
                          child: AspectRatio(
                            aspectRatio: 2 / 3,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: foreground.withValues(alpha: .08),
                                borderRadius: KBorderRadius.r8.radius,
                              ),
                            ),
                          ),
                        )
                      : _touchable(itemBuilder(context, index, width)),
                ),
            ],
          ),
        ],
      );
    },
  );
}
