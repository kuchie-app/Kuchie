// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:math';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../constants/app_sizes.dart';
import '../../../constants/enum.dart';
import '../../../features/manga_book/domain/manga/manga_model.dart';
import '../../../features/manga_book/presentation/manga_thumbnail_viewer/cover_viewer.dart';
import '../../../utils/extensions/custom_extensions.dart';
import '../../../utils/theme/brand.dart';
import '../../custom_circular_progress_indicator.dart';
import '../../server_image.dart';
import '../../web_route_link.dart';
import '../providers/manga_cover_providers.dart';
import '../widgets/continue_reading_button.dart';
import '../widgets/manga_badges.dart';

const double _kBookAspectRatio = 2 / 3;

/// Height/width bounds prevent long-strip overflow and extremely wide cover collapse.
const double _kFreeformMinHeightFactor = 1.0;
const double _kFreeformMaxHeightFactor = 10 / 3;

const double _kTitleFontSize = 12;
const double _kTitleLineFactor = 1.5;
const double _kTitlePadding = 4;

/// Title size on the cover for a card [width] wide: 12 on small cards, 13
/// and 14 on the roomier ones (two columns on a phone are about 190 wide).
double overlayTitleFontSize(double width) => width >= 170
    ? 14
    : width >= 130
    ? 13
    : 12;

/// Eased rather than linear, so the fade shows no band where it starts and
/// the text rows sit on 65 to 88 % black: white text stays above 7:1 even
/// on a white cover.
const overlayTitleScrim = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  stops: [0, .22, .45, .7, 1],
  colors: [
    Color(0x00000000),
    Color(0x40000000),
    Color(0xA6000000),
    Color(0xCC000000),
    Color(0xE0000000),
  ],
);

/// Cap title share to prevent overflow at extreme text scales.
const double _kMaxTitleShare = .45;

double _titleBlockHeight(BuildContext context, int maxLines) =>
    MediaQuery.textScalerOf(context).scale(_kTitleFontSize) *
        _kTitleLineFactor *
        maxLines +
    _kTitlePadding * 2;

class MangaCoverGridTile extends StatefulWidget {
  const MangaCoverGridTile({
    super.key,
    this.manga,
    this.onPressed,
    this.onLongPress,
    this.onContinueReading,
    this.showTitle = true,
    this.titleBelow = false,
    this.showBadges = true,
    this.showCountBadges = false,
    this.showDarkOverlay = true,
    this.selected = false,
    this.showSelectedCheck = true,
    this.gridStyle = LibraryGridStyle.uniform,
    this.outlineOnCovers = false,
    this.borderRadius,
    this.limitTitleLines = true,
    this.highlighted = false,
    this.linkLocation,
    this.coverImage,
    this.fallbackCoverImage,
    this.coverUrlOverride,
    this.coverVersionOverride,
    this.fallbackImageUrlOverride,
    this.fallbackCoverVersionOverride,
    this.titleOverride,
    this.badgeCountOverride,
    this.subtitle,
    this.subtitleSuffix,
    this.dimmed = false,
  });
  final MangaDto? manga;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;

  final ImageProvider? coverImage;
  final ImageProvider? fallbackCoverImage;
  final String? coverUrlOverride;
  final String? coverVersionOverride;
  final String? fallbackImageUrlOverride;
  final String? fallbackCoverVersionOverride;
  final String? titleOverride;
  final int? badgeCountOverride;
  final String? subtitle;
  final Widget? subtitleSuffix;
  final bool dimmed;

  /// Non-null adds a button opening the next unread chapter.
  final VoidCallback? onContinueReading;
  final bool showCountBadges;
  final bool showTitle;

  /// Draw the title below the cover; showTitle does not control this title.
  final bool titleBelow;
  final bool showBadges;
  final bool showDarkOverlay;

  final bool selected;
  final bool showSelectedCheck;

  /// Uniform fills the cell; freeform styles derive height from the cover art.
  final LibraryGridStyle gridStyle;

  /// The selected border takes precedence over this cover outline.
  final bool outlineOnCovers;
  final BorderRadius? borderRadius;

  /// False uses the whole available title slot instead of a two-line cap.
  final bool limitTitleLines;

  /// Let an embedding row drive the same highlight as cover hover/focus.
  final bool highlighted;

  final String? linkLocation;

  @override
  State<MangaCoverGridTile> createState() => _MangaCoverGridTileState();
}

class _MangaCoverGridTileState extends State<MangaCoverGridTile> {
  var _hovered = false;
  var _focused = false;
  var _pointerFocused = false;
  late final _focusNode = FocusNode(onKeyEvent: _onKeyEvent);

  /// The card is the costly part (cover image, badges, title). A library
  /// reload hands every tile a fresh but equal series, so the card is kept
  /// while nothing it draws has changed and only changed tiles rebuild.
  Widget? _card;
  Object? _cardInputs;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Theme or media changes reach the card through this context.
    _card = null;
  }

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_onHighlightModeChanged);
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_onHighlightModeChanged);
    _focusNode.dispose();
    super.dispose();
  }

  void _onHighlightModeChanged(FocusHighlightMode mode) {
    if (_focused) setState(() {});
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (_pointerFocused && event is KeyDownEvent) {
      setState(() => _pointerFocused = false);
    }
    return KeyEventResult.ignored;
  }

  bool get _overlayTitle => widget.showTitle && !widget.titleBelow;

  String? get _coverUrl =>
      widget.coverUrlOverride ?? widget.manga?.displayCoverUrl;

  String get _title => widget.titleOverride ?? widget.manga?.title ?? '';

  bool get _keyboardFocused =>
      _focused &&
      !_pointerFocused &&
      FocusManager.instance.highlightMode == FocusHighlightMode.traditional;

  @override
  Widget build(BuildContext context) {
    final freeform = widget.gridStyle.isFreeform;
    final inputs = (
      widget.manga,
      widget.coverImage,
      widget.fallbackCoverImage,
      widget.coverUrlOverride,
      widget.coverVersionOverride,
      widget.fallbackImageUrlOverride,
      widget.fallbackCoverVersionOverride,
      widget.titleOverride,
      widget.badgeCountOverride,
      widget.onContinueReading != null,
      widget.showTitle,
      widget.titleBelow,
      widget.showBadges,
      widget.showCountBadges,
      widget.showDarkOverlay,
      widget.selected,
      widget.showSelectedCheck,
      widget.gridStyle,
      widget.outlineOnCovers,
      widget.borderRadius,
      widget.highlighted,
      widget.dimmed,
      _hovered,
      _keyboardFocused,
    );
    if (_card == null || inputs != _cardInputs) {
      _cardInputs = inputs;
      _card = _buildCard(
        context,
        outline: widget.outlineOnCovers,
        freeform: freeform,
      );
    }
    final card = _card!;
    return WebRouteLink(
      location: widget.linkLocation,
      builder: (context, openInNewTab) => InkResponse(
        focusNode: _focusNode,
        hoverColor: Colors.transparent,
        highlightColor: Colors.transparent,
        splashColor: Colors.transparent,
        focusColor: Colors.transparent,
        onTapDown: (_) => setState(() => _pointerFocused = true),
        onHover: (hovered) => setState(() => _hovered = hovered),
        onFocusChange: (focused) => setState(() {
          _focused = focused;
          if (!focused) _pointerFocused = false;
        }),
        onTap: () {
          _focusNode.requestFocus();
          if (widget.onPressed != null) {
            WebRouteLink.handleTap(openInNewTab, widget.onPressed!);
          } else if (widget.manga != null) {
            openCoverViewer(context, widget.manga!);
          }
          // Manga-less cards always set onPressed, so there is no default tap.
        },
        onLongPress: widget.onLongPress,
        child: freeform
            // Avoid vertical stretch; bottom-align variable covers within each aligned-grid row.
            ? Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment:
                    widget.gridStyle == LibraryGridStyle.nonUniform
                    ? MainAxisAlignment.end
                    : MainAxisAlignment.start,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  card,
                  if (widget.titleBelow)
                    _TitleBlock(
                      title: _title,
                      limitLines: widget.limitTitleLines,
                      subtitle: widget.subtitle,
                      subtitleSuffix: widget.subtitleSuffix,
                      dimmed: widget.dimmed,
                    ),
                ],
              )
            : widget.titleBelow
            ? LayoutBuilder(
                builder: (context, constraints) {
                  final textLines = _titleBlockHeight(
                    context,
                    widget.subtitle == null ? 2 : 3,
                  );
                  final cap = constraints.hasBoundedHeight
                      ? constraints.maxHeight * _kMaxTitleShare
                      : textLines;
                  final blockHeight = widget.limitTitleLines
                      ? min(textLines, cap)
                      : cap;
                  return Column(
                    // A narrow cover must not shrink its card.
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: card),
                      SizedBox(
                        height: blockHeight,
                        child: _TitleBlock(
                          title: _title,
                          limitLines: widget.limitTitleLines,
                          subtitle: widget.subtitle,
                          subtitleSuffix: widget.subtitleSuffix,
                          dimmed: widget.dimmed,
                        ),
                      ),
                    ],
                  );
                },
              )
            : card,
      ),
    );
  }

  /// Always the latest callback, so a kept card never calls a stale one.
  void _continueReading() => widget.onContinueReading?.call();

  Widget _buildCard(
    BuildContext context, {
    required bool outline,
    required bool freeform,
  }) {
    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: widget.borderRadius ?? KBorderRadius.r12.radius,
        side: widget.selected
            ? BorderSide(color: context.theme.colorScheme.primary, width: 3)
            : _hovered || _keyboardFocused || widget.highlighted
            ? BorderSide(color: context.theme.colorScheme.primary, width: 2)
            : outline
            ? BorderSide(
                color: context.theme.colorScheme.outlineVariant,
                width: 1,
              )
            : BorderSide.none,
      ),
      // GridTile uses Positioned.fill; a freeform Stack must size itself from the cover.
      child: Stack(
        fit: freeform ? StackFit.loose : StackFit.passthrough,
        children: [
          widget.dimmed
              ? Opacity(
                  opacity: .55,
                  child: _cover(context, freeform: freeform),
                )
              : _cover(context, freeform: freeform),
          if (_overlayTitle)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _overlayTitleBar(context),
            ),
          if (widget.badgeCountOverride != null &&
              widget.badgeCountOverride! > 0)
            Positioned(
              top: 8,
              left: 8,
              child: _CountBadge(count: widget.badgeCountOverride!),
            )
          else if (widget.showBadges && widget.manga != null)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: MangaBadgesRow(
                manga: widget.manga!,
                showCountBadges: widget.showCountBadges,
              ),
            ),
          if (widget.selected && widget.showSelectedCheck)
            Positioned(
              top: 4,
              right: 4,
              child: Icon(
                FluentIcons.checkmark_circle_24_filled,
                color: context.theme.colorScheme.primary,
                shadows: const [Shadow(blurRadius: 4)],
              ),
            ),
          // Overlay only without an overlaid title; otherwise share the footer to avoid covering text.
          if (widget.onContinueReading != null &&
              !widget.selected &&
              !_overlayTitle)
            Positioned(
              right: 6,
              bottom: 6,
              child: ContinueReadingButton(onPressed: _continueReading),
            ),
          if (widget.showBadges && widget.manga != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _CoverReadProgressBar(manga: widget.manga!),
            ),
        ],
      ),
    );
  }

  /// The title sits on its own scrim, the same on every cover and height:
  /// it fades in above the text and is darkest under it, so white text keeps
  /// its contrast on light art too. Larger cards get larger text.
  Widget _overlayTitleBar(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final fontSize = overlayTitleFontSize(constraints.maxWidth);
      return DecoratedBox(
        decoration: const BoxDecoration(gradient: overlayTitleScrim),
        child: Padding(
          // The fade above the text.
          padding: EdgeInsets.only(top: fontSize * 2.5),
          child: ListTile(
            contentPadding: const EdgeInsets.fromLTRB(10, 0, 8, 2),
            dense: true,
            title: Text(
              _title,
              overflow: TextOverflow.ellipsis,
              maxLines: 2,
              // Cover-art text stays white over a black scrim, independent of the theme.
              style: TextStyle(
                color: OnImage.text,
                fontSize: fontSize,
                fontWeight: FontWeight.w600,
                height: 1.3,
                shadows: const [Shadow(color: OnImage.shadow, blurRadius: 3)],
              ),
            ),
            trailing: widget.onContinueReading != null
                ? ContinueReadingButton(
                    onPressed: _continueReading,
                    size: 28,
                    iconSize: 16,
                  )
                : null,
          ),
        ),
      );
    },
  );

  Widget _cover(BuildContext context, {required bool freeform}) {
    final coverUrl = _coverUrl;
    if (coverUrl.isBlank && widget.coverImage == null) {
      // As ServerImage shows a cover that fails to load.
      final fallback = Center(
        child: Icon(
          FluentIcons.image_off_24_regular,
          color: context.colorScheme.onSurfaceVariant,
        ),
      );
      return freeform
          ? AspectRatio(aspectRatio: _kBookAspectRatio, child: fallback)
          : fallback;
    }

    final Widget image = Container(
      foregroundDecoration: BoxDecoration(
        border: Border.all(width: 0, color: context.theme.canvasColor),
        boxShadow: widget.showDarkOverlay
            ? [
                BoxShadow(
                  color: context.theme.canvasColor.withValues(alpha: .5),
                ),
              ]
            : null,
      ),
      // Decode at tile size to keep full-resolution covers from exhausting the image-cache budget.
      child: LayoutBuilder(
        builder: (context, constraints) {
          final cacheWidth = constraints.hasBoundedWidth
              ? (constraints.maxWidth * MediaQuery.devicePixelRatioOf(context))
                    .round()
                    .clamp(1, 1 << 16)
              : null;
          if (widget.coverImage case final image?) {
            return Image(
              image: ResizeImage.resizeIfNeeded(cacheWidth, null, image),
              fit: freeform ? BoxFit.fitWidth : BoxFit.cover,
              errorBuilder: (_, _, _) {
                const placeholder = Center(child: Icon(Icons.book_outlined));
                final fallback = widget.fallbackCoverImage;
                if (fallback == null || fallback == image) return placeholder;
                return Image(
                  image: ResizeImage.resizeIfNeeded(cacheWidth, null, fallback),
                  fit: freeform ? BoxFit.fitWidth : BoxFit.cover,
                  errorBuilder: (_, _, _) => placeholder,
                );
              },
            );
          }
          return ServerImage(
            imageUrl: coverUrl ?? "",
            fallbackImageUrl:
                widget.fallbackImageUrlOverride ?? widget.manga?.thumbnailUrl,
            coverVersion:
                widget.coverVersionOverride ?? widget.manga?.coverVersion,
            fallbackCoverVersion:
                widget.fallbackCoverVersionOverride ??
                widget.manga?.thumbnailUrlLastFetched,
            memCacheWidth: cacheWidth,
            // Match shimmer to cover geometry so decoded art does not shift the grid.
            progressIndicatorBuilder: freeform
                ? (context, url, progress) => const _FreeformCoverPlaceholder()
                : null,
          );
        },
      ),
    );
    if (!freeform) return image;

    // Loosen height only; preserve the column width.
    return SizedBox(
      width: double.infinity,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : 0.0;
          return ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: width * _kFreeformMinHeightFactor,
              maxHeight: width * _kFreeformMaxHeightFactor,
            ),
            child: image,
          );
        },
      ),
    );
  }
}

/// Uncapped titles wrap in growing tiles; uniform tiles cap at a whole-line boundary.
class _TitleBlock extends StatelessWidget {
  const _TitleBlock({
    required this.title,
    required this.limitLines,
    this.subtitle,
    this.subtitleSuffix,
    this.dimmed = false,
  });

  final String title;
  final bool limitLines;
  final String? subtitle;
  final Widget? subtitleSuffix;
  final bool dimmed;

  static const _style = TextStyle(
    fontSize: _kTitleFontSize,
    height: _kTitleLineFactor,
  );

  /// Skia ellipsis with null maxLines collapses to one line; uncapped text must wrap.
  static Widget _text(String title, int? maxLines, [Color? color]) => Text(
    title,
    maxLines: maxLines,
    softWrap: true,
    overflow: maxLines == null ? TextOverflow.clip : TextOverflow.ellipsis,
    style: color == null ? _style : _style.copyWith(color: color),
  );

  @override
  Widget build(BuildContext context) {
    final scheme = context.theme.colorScheme;
    final dimmedColor = scheme.onSurface.withValues(alpha: 0.38);
    Widget titleWidget({bool flex = false}) {
      final uncapped = limitLines
          ? _text(title, 2, dimmed ? dimmedColor : null)
          : LayoutBuilder(
              builder: (context, constraints) {
                if (!constraints.hasBoundedHeight) {
                  return _text(title, null, dimmed ? dimmedColor : null);
                }
                final lineHeight =
                    MediaQuery.textScalerOf(context).scale(_kTitleFontSize) *
                    _kTitleLineFactor;
                return _text(
                  title,
                  max(1, (constraints.maxHeight / lineHeight).floor()),
                  dimmed ? dimmedColor : null,
                );
              },
            );
      // Flexible keeps the title bounded by the capped block.
      return flex ? Flexible(child: uncapped) : uncapped;
    }

    Row subtitleRow() => Row(
      children: [
        Flexible(
          child: Text(
            subtitle!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _style.copyWith(
              color: dimmed ? dimmedColor : scheme.onSurfaceVariant,
            ),
          ),
        ),
        ?subtitleSuffix,
      ],
    );
    if (subtitle == null) {
      return Padding(
        padding: const EdgeInsets.all(_kTitlePadding),
        child: titleWidget(),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(_kTitlePadding),
      child: LayoutBuilder(
        builder: (context, constraints) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            titleWidget(flex: constraints.hasBoundedHeight),
            subtitleRow(),
          ],
        ),
      ),
    );
  }
}

class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final scheme = context.theme.colorScheme;
    return Container(
      constraints: const BoxConstraints(minWidth: 22, minHeight: 20),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: scheme.primary,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '$count',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: scheme.onPrimary,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          height: 1,
        ),
      ),
    );
  }
}

class _FreeformCoverPlaceholder extends StatelessWidget {
  const _FreeformCoverPlaceholder();

  @override
  Widget build(BuildContext context) => const AspectRatio(
    aspectRatio: _kBookAspectRatio,
    child: Center(child: KuchieShimmerIndicator()),
  );
}

/// Read fraction in (0,1], or null for no chapters/read progress; inconsistent counts are clamped.
double? coverReadFraction({
  required int totalChapters,
  required int unreadCount,
}) {
  if (totalChapters <= 0) return null;
  final read = (totalChapters - unreadCount).clamp(0, totalChapters);
  return read <= 0 ? null : read / totalChapters;
}

class _CoverReadProgressBar extends ConsumerWidget {
  const _CoverReadProgressBar({required this.manga});

  final MangaDto manga;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(readProgressBarProvider).ifNull()) {
      return const SizedBox.shrink();
    }
    final fraction = coverReadFraction(
      totalChapters: manga.chapters.totalCount,
      unreadCount: manga.user.unreadCount.getValueOnNullOrNegative(),
    );
    if (fraction == null) return const SizedBox.shrink();
    return LinearProgressIndicator(
      value: fraction,
      minHeight: 3,
      backgroundColor: Colors.black.withValues(alpha: 0.35),
      valueColor: AlwaysStoppedAnimation(context.theme.colorScheme.primary),
    );
  }
}
