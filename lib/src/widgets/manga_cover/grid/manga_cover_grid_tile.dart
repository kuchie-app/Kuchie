// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:math';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../constants/app_sizes.dart';
import '../../../constants/enum.dart';
import '../../../features/manga_book/domain/manga/manga_model.dart';
import '../../../features/manga_book/presentation/manga_thumbnail_viewer/cover_viewer.dart';
import '../../../utils/extensions/custom_extensions.dart';
import '../../../utils/motion/motion_tier.dart';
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

/// Title size on the cover: 15 on every grid, whatever the column count,
/// as iOS library apps draw it; 12 only on tiny thumbnails.
double overlayTitleFontSize(double width) =>
    width >= kOverlayTitleMinCardWidth ? kOverlayTitleFontSize : 12;

const kOverlayTitleFontSize = 15.0;
const kOverlayTitleMinCardWidth = 100.0;

/// SF Pro's own tracking at 15pt, which UIKit applies and Flutter does not;
/// without it cover titles read wider than in native apps.
const kOverlayTitleTracking = -0.23;

/// Share of the cover the title's scrim covers, from the bottom up.
const kOverlayScrimShare = .5;

/// The shade behind a cover title, as iOS library apps draw it: it starts
/// at half the cover's height and deepens evenly to 90 % black at the bottom
/// edge, so the art stays bright above the title.
const overlayTitleScrim = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  stops: [0, .2, .4, .6, .8, 1],
  colors: [
    Color(0x00000000),
    Color(0x2B000000),
    Color(0x52000000),
    Color(0x80000000),
    Color(0xB0000000),
    Color(0xE6000000),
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
    this.gridStyle = LibraryGridStyle.uniform,
    this.outlineOnCovers = false,
    this.borderRadius,
    this.cardMargin,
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

  /// Uniform fills the cell; freeform styles derive height from the cover art.
  final LibraryGridStyle gridStyle;

  /// The selected border takes precedence over this cover outline.
  final bool outlineOnCovers;
  final BorderRadius? borderRadius;

  /// Null keeps the Card's own 4 on each side; the iPhone grids pass zero
  /// and space covers with [kCoverGridGap] instead.
  final EdgeInsetsGeometry? cardMargin;

  /// False uses the whole available title slot instead of a two-line cap.
  final bool limitTitleLines;

  /// Let an embedding row drive the same highlight as cover hover/focus.
  final bool highlighted;

  final String? linkLocation;

  @override
  State<MangaCoverGridTile> createState() => _MangaCoverGridTileState();
}

class _MangaCoverGridTileState extends State<MangaCoverGridTile>
    with SingleTickerProviderStateMixin {
  /// Made with the first touch: a cover nobody presses has nothing to run.
  AnimationController? _press;

  /// How small a cover gets under the finger.
  static const _pressedScale = .96;

  var _hovered = false;
  var _focused = false;
  var _pointerFocused = false;
  late final _focusNode = FocusNode(onKeyEvent: _onKeyEvent);

  /// The card is the costly part (cover image, badges). A library reload
  /// hands every tile a fresh but equal series, so the card is kept while
  /// nothing it draws has changed and only changed tiles rebuild.
  Widget? _cachedCard;
  Object? _cardInputs;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Theme or media changes reach the card through this context.
    _cachedCard = null;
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
    _press?.dispose();
    super.dispose();
  }

  /// The cover gives way under the finger, so a touch is answered at once.
  void _sink() {
    if (context.motionTier == MotionTier.off) return;
    (_press ??= AnimationController(vsync: this))
      ..duration = context.motionDuration(const Duration(milliseconds: 100))
      ..reverseDuration = context.motionDuration(
        const Duration(milliseconds: 240),
      )
      ..forward();
  }

  void _rise() {
    final press = _press;
    if (press == null) return;
    if (press.status == AnimationStatus.forward) {
      // A quick tap is over as soon as it is known: show it all the same.
      press.forward().whenComplete(press.reverse);
    } else {
      press.reverse();
    }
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
    // Every input but the tap callbacks: an extra key only costs a rebuild,
    // a missing one would leave a stale card.
    final inputs = [
      widget.manga,
      widget.coverImage,
      widget.fallbackCoverImage,
      widget.coverUrlOverride,
      widget.coverVersionOverride,
      widget.fallbackImageUrlOverride,
      widget.fallbackCoverVersionOverride,
      widget.titleOverride,
      widget.badgeCountOverride,
      widget.subtitle,
      widget.subtitleSuffix,
      widget.dimmed,
      widget.onContinueReading != null,
      widget.showCountBadges,
      widget.showTitle,
      widget.titleBelow,
      widget.showBadges,
      widget.showDarkOverlay,
      widget.selected,
      widget.gridStyle,
      widget.outlineOnCovers,
      widget.borderRadius,
      widget.cardMargin,
      widget.limitTitleLines,
      widget.highlighted,
      _hovered,
      _keyboardFocused,
    ];
    final cardInputs = _cardInputs;
    if (_cachedCard == null ||
        cardInputs is! List<Object?> ||
        !listEquals(cardInputs, inputs)) {
      _cardInputs = inputs;
      _cachedCard = _card(
        context,
        outline: widget.outlineOnCovers,
        freeform: freeform,
      );
    }
    final card = _cachedCard!;
    return WebRouteLink(
      location: widget.linkLocation,
      builder: (context, openInNewTab) => InkResponse(
        focusNode: _focusNode,
        hoverColor: Colors.transparent,
        highlightColor: Colors.transparent,
        splashColor: Colors.transparent,
        focusColor: Colors.transparent,
        onTapDown: (_) {
          _sink();
          setState(() => _pointerFocused = true);
        },
        onTapUp: (_) => _rise(),
        onTapCancel: _rise,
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
        child: ScaleTransition(
          scale:
              _press
                  ?.drive(CurveTween(curve: Curves.easeOut))
                  .drive(Tween(begin: 1, end: _pressedScale)) ??
              kAlwaysCompleteAnimation,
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
      ),
    );
  }

  /// Always the latest callback, so a kept card never calls a stale one.
  void _continueReading() => widget.onContinueReading?.call();

  Widget _card(
    BuildContext context, {
    required bool outline,
    required bool freeform,
  }) {
    return Card(
      margin: widget.cardMargin,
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
            const Positioned.fill(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: FractionallySizedBox(
                  widthFactor: 1,
                  heightFactor: kOverlayScrimShare,
                  child: DecoratedBox(
                    decoration: BoxDecoration(gradient: overlayTitleScrim),
                  ),
                ),
              ),
            ),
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
              top: kCoverBadgeInsets.top,
              left: kCoverBadgeInsets.left,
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
                padding: kCoverBadgeInsets,
              ),
            ),
          if (widget.selected)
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

  /// The title over the bottom of the cover, on [overlayTitleScrim].
  Widget _overlayTitleBar(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final fontSize = overlayTitleFontSize(constraints.maxWidth);
      // Measures as a dense ListTile, which it was: its ink, focus and
      // animated text took a third of building a cover, for nothing.
      return ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(9, 8, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: DefaultTextStyle(
                  style: Theme.of(context).textTheme.bodyLarge!,
                  child: Text(
                    _title,
                    overflow: TextOverflow.ellipsis,
                    maxLines: 2,
                    // Cover-art text stays white over a black scrim,
                    // independent of the theme.
                    style: TextStyle(
                      color: OnImage.text,
                      fontSize: fontSize,
                      letterSpacing: fontSize == kOverlayTitleFontSize
                          ? kOverlayTitleTracking
                          : 0,
                      height: 1.3,
                      shadows: const [
                        Shadow(color: OnImage.shadow, blurRadius: 3),
                      ],
                    ),
                  ),
                ),
              ),
              if (widget.onContinueReading != null) ...[
                const SizedBox(width: 16),
                ContinueReadingButton(
                  onPressed: _continueReading,
                  size: 28,
                  iconSize: 16,
                ),
              ],
            ],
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
          noCoverIcon(isDocument: widget.manga?.isDocument ?? false),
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
    final theme = context.theme;
    return Container(
      height: 20,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: kCoverBadgeTextInset),
      decoration: BoxDecoration(
        color: theme.accent,
        borderRadius: BorderRadius.circular(kCoverBadgeRadius),
      ),
      child: Text(
        '$count',
        textAlign: TextAlign.center,
        style: coverBadgeText(theme.onAccent),
        // As much as the 20 points hold.
        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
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
    return coverReadLine(context, fraction);
  }
}

/// The line along the bottom of a cover: how much of it was read.
Widget coverReadLine(BuildContext context, double fraction) =>
    LinearProgressIndicator(
      value: fraction,
      minHeight: 3,
      backgroundColor: Colors.black.withValues(alpha: 0.35),
      valueColor: AlwaysStoppedAnimation(context.theme.colorScheme.primary),
    );
