// Copyright (c) 2023 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:ui';

import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/motion/reduce_motion.dart';
import '../../../../utils/platform/platform_runtime.dart';
import '../../../../widgets/ios/apple_glass_toolbar.dart';
import '../../../../widgets/server_image.dart';
import '../../domain/manga/manga_model.dart';
import '../manga_details/controller/manga_details_controller.dart';
import 'cover_viewer.dart';

class MangaThumbnailViewer extends ConsumerWidget {
  const MangaThumbnailViewer({
    super.key,
    required this.manga,
    this.animation = kAlwaysCompleteAnimation,
    this.origin,
  });

  final MangaDto manga;

  /// The route's animation: the cover flies from [origin] as it runs.
  final Animation<double> animation;

  /// The tapped cover, in this page's coordinates; null opens in place.
  /// The page fills its navigator, as [coverOrigin] measures it.
  final Rect? origin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final customCover = ref.watch(mangaCustomCoverProvider(mangaId: manga.id));
    final custom = customCover?.trim();
    final hasCustom = custom != null && custom.isNotEmpty;
    final imageUrl = hasCustom ? custom : manga.thumbnailUrl ?? '';
    final coverVersion = hasCustom ? null : manga.thumbnailUrlLastFetched;
    final actions = coverGlassActions(
      context,
      ref,
      manga,
      imageUrl: imageUrl,
      coverVersion: coverVersion,
      custom: custom,
      onClose: () => context.pop(),
    );
    // Out with a whisper of overshoot, like glass settling; back quickly at
    // first and easing as it lands on the card.
    final motion = CurvedAnimation(
      parent: animation,
      curve: const Cubic(0.2, 1.06, 0.32, 1),
      reverseCurve: Curves.easeInCubic,
    );
    final fade = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOut,
      reverseCurve: Curves.easeIn,
    );
    final buttonsFade = CurvedAnimation(
      parent: animation,
      curve: const Interval(0.45, 1, curve: Curves.easeOut),
      reverseCurve: const Interval(0.6, 1, curve: Curves.easeIn),
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: () => context.pop(),
              child: AnimatedBuilder(
                animation: fade,
                // The page behind blurs in as the cover rises from it.
                builder: (context, child) => isAndroidRuntime
                    ? ColoredBox(
                        color: context.colorScheme.surface.withValues(
                          alpha: .92 * fade.value,
                        ),
                        child: child,
                      )
                    : BackdropFilter(
                        filter: ImageFilter.blur(
                          sigmaX: 16 * fade.value,
                          sigmaY: 16 * fade.value,
                        ),
                        child: ColoredBox(
                          color: context.colorScheme.surface.withValues(
                            alpha: 0.35 * fade.value,
                          ),
                          child: child,
                        ),
                      ),
                child: InteractiveViewer(
                  maxScale: 4,
                  child: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 72),
                      child: _FlyingCover(
                        animation: context.reduceMotion ? fade : motion,
                        // Reduce Motion: no flight, the cover fades in place.
                        origin: context.reduceMotion
                            ? null
                            // From page coordinates into the padded area.
                            : origin?.shift(
                                -Offset(
                                  MediaQuery.paddingOf(context).left + 16,
                                  MediaQuery.paddingOf(context).top + 16,
                                ),
                              ),
                        imageUrl: imageUrl,
                        fallbackImageUrl: manga.thumbnailUrl,
                        coverVersion: coverVersion,
                        fallbackCoverVersion: manga.thumbnailUrlLastFetched,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          // The page below's glass buttons are native views, which the blur
          // cannot reach: a soft scrim over the bar keeps them from showing
          // sharp through it.
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: MediaQuery.paddingOf(context).top + kToolbarHeight + 24,
            child: IgnorePointer(
              child: FadeTransition(
                opacity: fade,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      // Solid over the bar, then gone a little below it.
                      colors: [
                        context.colorScheme.surface,
                        context.colorScheme.surface,
                        context.colorScheme.surface.withValues(alpha: 0),
                      ],
                      stops: const [0, 0.8, 1],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 4,
            right: 4,
            bottom: 4,
            child: SafeArea(
              top: false,
              child: FadeTransition(
                opacity: buttonsFade,
                child: Center(
                  child: AppleGlassToolbar(joined: true, actions: actions),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The cover, flown from [origin] (in page coordinates) to its full size in
/// the space it is given. It starts in the card's shape and corners and ends
/// in the image's own proportions, so nothing jumps when it lands.
class _FlyingCover extends StatefulWidget {
  const _FlyingCover({
    required this.animation,
    required this.origin,
    required this.imageUrl,
    required this.fallbackImageUrl,
    required this.coverVersion,
    required this.fallbackCoverVersion,
  });

  final Animation<double> animation;
  final Rect? origin;
  final String imageUrl;
  final String? fallbackImageUrl;
  final String? coverVersion;
  final String? fallbackCoverVersion;

  @override
  State<_FlyingCover> createState() => _FlyingCoverState();
}

class _FlyingCoverState extends State<_FlyingCover> {
  /// Width over height of the full image, once it has loaded.
  double? _aspect;
  ImageStream? _stream;
  ImageStreamListener? _listener;

  void _measure(ImageProvider provider) {
    final stream = provider.resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    _forget();
    _listener = ImageStreamListener((info, _) {
      final aspect = info.image.width / info.image.height;
      if (mounted && aspect.isFinite && aspect > 0 && aspect != _aspect) {
        // Measured while building the image: set it after this frame.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() => _aspect = aspect);
        });
      }
    });
    _stream = stream..addListener(_listener!);
  }

  void _forget() {
    if (_listener case final listener?) _stream?.removeListener(listener);
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() {
    _forget();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = ServerImage(
      imageUrl: widget.imageUrl,
      fallbackImageUrl: widget.fallbackImageUrl,
      coverVersion: widget.coverVersion,
      fallbackCoverVersion: widget.fallbackCoverVersion,
      progressIndicatorBuilder: (context, _, _) =>
          ColoredBox(color: context.colorScheme.surfaceContainerHighest),
      imageBuilder: (context, provider) {
        _measure(provider);
        return Image(image: provider, fit: BoxFit.cover, gaplessPlayback: true);
      },
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final area = Offset.zero & constraints.biggest;
        final origin = widget.origin;
        // Until the image is measured, the card's own shape stands in.
        final aspect =
            _aspect ??
            (origin != null && origin.height > 0
                ? origin.width / origin.height
                : 2 / 3);
        final target = _fit(aspect, area);
        final start = origin;
        return AnimatedBuilder(
          animation: widget.animation,
          builder: (context, child) {
            final t = widget.animation.value;
            final rect = start == null ? target : Rect.lerp(start, target, t)!;
            final radius = lerpDouble(12, 18, t.clamp(0, 1))!;
            return Stack(
              children: [
                Positioned.fromRect(
                  rect: rect,
                  child: Opacity(
                    opacity: start == null ? t.clamp(0, 1) : 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(radius),
                        boxShadow: [
                          BoxShadow(
                            color: context.colorScheme.shadow.withValues(
                              alpha: 0.3 * t.clamp(0, 1),
                            ),
                            blurRadius: 32,
                            offset: const Offset(0, 12),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(radius),
                        child: child,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
          child: image,
        );
      },
    );
  }

  static Rect _fit(double aspect, Rect area) {
    var width = area.width;
    var height = width / aspect;
    if (height > area.height) {
      height = area.height;
      width = height * aspect;
    }
    return Rect.fromCenter(center: area.center, width: width, height: height);
  }
}
