import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../constants/enum.dart';
import '../../../../../routes/navigation.dart';
import '../../../../../routes/router_config.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/misc/copy_with_feedback.dart';
import '../../../../../utils/motion/pop_on_change.dart';
import '../../../../../utils/motion/reduce_motion.dart';
import '../../../../../utils/theme/brand.dart';
import '../../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../../../widgets/manga_cover/grid/manga_cover_grid_tile.dart';
import '../../../domain/manga/manga_model.dart';
import '../controller/resume_chapter.dart';
import 'manga_rating_bar.dart';
import 'source_menu.dart';

class SeriesAppBarTitle extends StatelessWidget {
  const SeriesAppBarTitle({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: title,
    child: LayoutBuilder(
      builder: (context, constraints) {
        var size = 20.0;
        final base = context.textTheme.titleMedium!.copyWith(
          fontWeight: FontWeight.w600,
          height: 1.25,
        );
        while (size > 15) {
          final painter = TextPainter(
            text: TextSpan(
              text: title,
              style: base.copyWith(fontSize: size),
            ),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 1,
          )..layout();
          final fits = painter.width <= constraints.maxWidth;
          painter.dispose();
          if (fits) break;
          size--;
        }
        return Text(
          title,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          style: base.copyWith(fontSize: size),
        );
      },
    ),
  );
}

class SeriesHeader extends ConsumerWidget {
  const SeriesHeader({
    super.key,
    required this.manga,
    required this.onLibraryPressed,
    this.libraryBurst,
    this.onSourcePressed,
    this.belowStatus,
  });

  final MangaDto manga;
  final VoidCallback onLibraryPressed;

  /// How long the heart waits to burst after the reader added the series; null
  /// when it doesn't.
  final Duration? libraryBurst;

  /// Opens the source by tapping its name.
  final VoidCallback? onSourcePressed;
  final Widget? belowStatus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final desktop = context.windowSizeClass >= WindowSizeClass.expanded;
    final coverWidth = desktop ? 180.0 : 140.0;
    final next = desktop ? ref.watch(resumeChapterProvider(manga.id)) : null;
    final status = MangaStatus.fromJson(manga.status.name);
    final inLibrary = manga.user.inLibrary.ifNull();
    final sourceName =
        sourceCountLabel(context, ref, manga.id) ?? manga.source?.displayName;
    final resumeLabel = manga.user.lastReadChapter?.hasReadingProgress == true
        ? context.l10n.resume
        : context.l10n.start;
    final libraryLabel = inLibrary
        ? context.l10n.inLibrary
        : context.l10n.addToLibrary;
    // Switch layout when measured labels, padding, and icons no longer fit beside the cover.
    final resumeWidth = next != null
        ? _pillWidth(context, resumeLabel, filled: true)
        : 0.0;
    final libraryWidth = _pillWidth(context, libraryLabel, filled: false);
    final controlsWidth = resumeWidth + libraryWidth + (next != null ? 10 : 0);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        16,
        8,
        16,
        16,
      ).onDesktopPageLine(context, top: true),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final infoWidth = constraints.maxWidth - coverWidth - 18;
          final stackControls = controlsWidth > infoWidth;
          final halfWidth = (constraints.maxWidth - 10) / 2;
          final equalButtons =
              halfWidth >= resumeWidth && halfWidth >= libraryWidth;
          Widget stacked(Widget pill, double width) =>
              Expanded(flex: equalButtons ? 1 : width.ceil(), child: pill);
          Widget resumePill() => SeriesHeaderPill(
            filled: true,
            icon: FluentIcons.play_24_regular,
            label: resumeLabel,
            onPressed: () => ReaderRoute(
              mangaId: next!.mangaId,
              chapterId: next.id,
              showReaderLayoutAnimation: true,
            ).push(context),
          );
          Widget libraryPill() => SeriesHeaderPill(
            icon: inLibrary
                ? FluentIcons.heart_24_filled
                : FluentIcons.heart_24_regular,
            burst: libraryBurst != null,
            burstAfter: libraryBurst ?? Duration.zero,
            label: libraryLabel,
            onPressed: onLibraryPressed,
          );
          final controls = Row(
            key: const ValueKey('series-header-controls'),
            children: [
              if (next != null) ...[
                Flexible(flex: resumeWidth.ceil(), child: resumePill()),
                const SizedBox(width: 10),
              ],
              Flexible(flex: libraryWidth.ceil(), child: libraryPill()),
            ],
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: Alignment.topCenter,
                      child: SizedBox(
                        key: const ValueKey('series-header-cover'),
                        width: coverWidth,
                        height: coverWidth * 1.5,
                        child: CardTheme(
                          data: CardTheme.of(
                            context,
                          ).copyWith(margin: EdgeInsets.zero),
                          child: MangaCoverGridTile(
                            manga: manga,
                            showBadges: false,
                            showTitle: false,
                            showDarkOverlay: false,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 18),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 4),
                          if (!desktop) ...[
                            // Tap copies; press and hold searches.
                            InkWell(
                              onTap: () =>
                                  copyWithFeedback(context, manga.title),
                              onLongPress: () =>
                                  openGlobalSearch(context, query: manga.title),
                              // Long titles stop at two lines; tapping still
                              // copies the full title.
                              child: Text(
                                manga.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: context.textTheme.titleLarge,
                              ),
                            ),
                            const SizedBox(height: 6),
                          ],
                          // An unknown author or status is left out.
                          if (manga.author.isNotBlank) ...[
                            InkWell(
                              onTap: () =>
                                  copyWithFeedback(context, manga.author!),
                              onLongPress: () => openGlobalSearch(
                                context,
                                query: manga.author,
                              ),
                              child: Text(
                                manga.author!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.textTheme.bodyMedium,
                              ),
                            ),
                            const SizedBox(height: 6),
                          ],
                          Row(
                            children: [
                              if (status != MangaStatus.unknown) ...[
                                Icon(
                                  status.icon,
                                  size: 16,
                                  color: context.colorScheme.onSurfaceVariant,
                                ),
                                const SizedBox(width: 4),
                              ],
                              Expanded(
                                child: Wrap(
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    if (status != MangaStatus.unknown)
                                      Text(
                                        status.toLocale(context),
                                        style: context.textTheme.bodySmall,
                                      ),
                                    if (sourceName != null) ...[
                                      if (status != MangaStatus.unknown)
                                        const Text(' • '),
                                      InkWell(
                                        onTap: onSourcePressed,
                                        child: Text(
                                          sourceName,
                                          style: context.textTheme.bodySmall,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (belowStatus != null) ...[
                            const SizedBox(height: 6),
                            belowStatus!,
                          ],
                          if (desktop) ...[
                            const Spacer(),
                            const SizedBox(height: 10),
                            MangaRatingBar(mangaId: manga.id, compact: true),
                            if (!stackControls) ...[
                              const SizedBox(height: 4),
                              controls,
                            ],
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (stackControls) ...[
                const SizedBox(height: 14),
                Row(
                  key: const ValueKey('series-header-stacked-controls'),
                  children: [
                    if (next != null) ...[
                      stacked(resumePill(), resumeWidth),
                      const SizedBox(width: 10),
                    ],
                    stacked(libraryPill(), libraryWidth),
                  ],
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

double _pillWidth(BuildContext context, String label, {required bool filled}) {
  final painter = TextPainter(
    text: TextSpan(
      text: label,
      style: context.textTheme.bodyMedium?.copyWith(
        fontWeight: FontWeight.w600,
      ),
    ),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final labelWidth = painter.width.ceilToDouble();
  painter.dispose();
  // Horizontal padding, the 20 px icon and its gap, matching SeriesHeaderPill.
  return labelWidth + (filled ? 44 : 40) + 20 + (filled ? 6 : 8);
}

class SeriesHeaderPill extends HookWidget {
  const SeriesHeaderPill({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.filled = false,
    this.burst,
    this.burstAfter = Duration.zero,
  });

  final IconData icon;

  /// As [PopOnChange.burst] of [icon].
  final bool? burst;
  final Duration burstAfter;
  final String label;
  final VoidCallback onPressed;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final hovered = useState(false);
    final pressed = useState(false);
    final focused = useState(false);
    final highlighted = hovered.value || focused.value;
    final theme = context.theme;
    final cs = theme.colorScheme;
    final radius = BorderRadius.circular(18);
    final fill = filled
        ? OnImage.text.withValues(
            alpha: pressed.value
                ? .24
                : highlighted
                ? .16
                : 0,
          )
        : cs.primary.withValues(
            alpha: pressed.value
                ? .26
                : highlighted
                ? .18
                : .10,
          );
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => hovered.value = true,
      onExit: (_) {
        hovered.value = false;
        pressed.value = false;
      },
      child: AnimatedContainer(
        duration: Duration(milliseconds: context.reduceMotion ? 0 : 120),
        decoration: BoxDecoration(
          color: filled ? theme.accent : null,
          borderRadius: radius,
          border: filled
              ? Border.fromBorderSide(theme.accentEdge)
              : Border.all(color: cs.primary.withValues(alpha: .45)),
          boxShadow: filled
              ? [
                  BoxShadow(
                    color: theme.accent.withValues(
                      alpha: highlighted ? .45 : .25,
                    ),
                    blurRadius: highlighted ? 22 : 18,
                    offset: const Offset(0, 6),
                  ),
                ]
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: radius,
          child: InkWell(
            onTap: onPressed,
            onFocusChange: (value) => focused.value = value,
            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            onHighlightChanged: (value) => pressed.value = value,
            borderRadius: radius,
            child: Ink(
              // Rounded itself and not cut, so the heart's burst can leave it.
              decoration: BoxDecoration(color: fill, borderRadius: radius),
              padding: EdgeInsets.symmetric(
                horizontal: filled ? 22 : 20,
                vertical: filled ? 12 : 11,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconTheme.merge(
                    data: IconThemeData(
                      size: 20,
                      color: filled ? theme.onAccent : cs.primary,
                    ),
                    child: PopOnChange(
                      value: icon,
                      burst: burst,
                      burstAfter: burstAfter,
                      child: Icon(icon),
                    ),
                  ),
                  SizedBox(width: filled ? 6 : 8),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: filled ? theme.onAccent : cs.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
