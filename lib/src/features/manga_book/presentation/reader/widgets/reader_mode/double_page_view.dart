// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/enum.dart';
import '../../../../../../utils/page_decode_cap.dart';
import '../../../../../../widgets/server_image.dart';
import '../../sharpen/page_sharpness.dart';
import '../../sharpen/sharpened_image_provider.dart';
import '../../translation/page_translation_overlay.dart';
import '../local_page_gate.dart';
import '../reader_page_loader.dart';
import 'paged_spread_mapping.dart';
import 'reader_page_file.dart';

/// Logical-pixel dead space between paired pages or around a wide page.
const double kCenterMargin = 16.0;

class DoublePageView extends StatelessWidget {
  const DoublePageView({
    super.key,
    required this.entry,
    required this.pages,
    required this.pageFit,
    required this.pageSize,
    required this.centerMargin,
    required this.rotateWide,
    required this.rotateWideInvert,
    required this.reversePair,
    required this.onPageWide,
    required this.onNaturalSize,
    this.naturalSize = false,
    this.cropBorders = false,
    this.sharpen = PageSharpen.off,
    this.preparePage,
    this.retryCount,
    this.decodeCap,
  });

  final SpreadEntry entry;

  final List<String> pages;

  /// Fit and decode caps match full-page rendering in the single-page viewer.
  final BoxFit? pageFit;
  final Size? pageSize;

  final CenterMarginType centerMargin;
  final bool rotateWide;
  final bool rotateWideInvert;

  /// Swap slot order within a pair (invertDoublePages XOR RTL).
  final bool reversePair;

  /// Reports a page's wide/portrait aspect once its image resolves, so the
  /// mapping can isolate/split it. Fires only for full-page slots.
  final void Function(int raw, bool isWide) onPageWide;

  /// Reports a page's decoded pixel size, which the viewport needs to place a
  /// page at its own size (Original size) and to bound panning.
  final void Function(int raw, Size natural) onNaturalSize;

  /// Render at decoded size for 1:1; magnifying a fitted image would blur it.
  final bool naturalSize;

  final bool cropBorders;

  /// How much the page on screen is sharpened.
  final PageSharpen sharpen;
  final Future<File> Function(String uri)? preparePage;
  final ValueListenable<int>? retryCount;

  /// Limits each page's decoded size on a device with little memory.
  final PageDecodeCap? decodeCap;

  bool get _marginOnDouble =>
      centerMargin == CenterMarginType.doublePage ||
      centerMargin == CenterMarginType.doubleAndWide;
  bool get _marginOnWide =>
      centerMargin == CenterMarginType.widePage ||
      centerMargin == CenterMarginType.doubleAndWide;

  @override
  Widget build(BuildContext context) {
    if (pages.isEmpty) {
      return const Center(child: ReaderPageLoader());
    }

    if (entry.first.half != PageHalf.full) {
      return _slot(entry.first);
    }

    if (!entry.isPair) {
      final wide = _slot(entry.first);
      if (_marginOnWide) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: kCenterMargin),
          child: wide,
        );
      }
      return wide;
    }

    final ordered = reversePair
        ? [entry.second!, entry.first]
        : [entry.first, entry.second!];
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(child: _slot(ordered[0], alignment: Alignment.centerRight)),
        if (_marginOnDouble) const SizedBox(width: kCenterMargin),
        Expanded(child: _slot(ordered[1], alignment: Alignment.centerLeft)),
      ],
    );
  }

  Widget _slot(PageUnit unit, {Alignment alignment = Alignment.center}) {
    if (unit.raw >= pages.length) {
      return const Center(child: ReaderPageLoader());
    }
    final url = pages[unit.raw];
    final child = ServerImage(
      showReloadButton: true,
      fit: pageFit,
      size: pageSize,
      appendApiToUrl: false,
      cropBorders: cropBorders,
      imageUrl: url,
      decodeCap: decodeCap,
      imageBuilder: (context, imageProvider) => _SpreadImage(
        imageUrl: url,
        imageProvider: imageProvider,
        raw: unit.raw,
        half: unit.half,
        rotateWide: rotateWide,
        rotateWideInvert: rotateWideInvert,
        fit: pageFit ?? BoxFit.contain,
        alignment: alignment,
        onPageWide: onPageWide,
        onNaturalSize: onNaturalSize,
        naturalSize: naturalSize,
        sharpen: sharpen,
      ),
      progressRetryBuilder: (context, downloadProgress, retry) => Center(
        child: ReaderPageLoader(
          progress: downloadProgress.progress,
          pageNumber: unit.raw + 1,
          onRetry: retry,
        ),
      ),
    );
    final prepare = preparePage;
    if (prepare == null) {
      // Local mode's online pages download on demand in the shared reader.
      return LocalPageGate(
        url: url,
        loading: Center(child: ReaderPageLoader(pageNumber: unit.raw + 1)),
        failed: (_) => Center(child: ReaderPageError(pageNumber: unit.raw + 1)),
        child: child,
      );
    }
    return ReaderPageFile(
      uri: url,
      prepare: prepare,
      pageNumber: unit.raw + 1,
      retryCount: retryCount!,
      builder: (_) => child,
    );
  }
}

class _SpreadImage extends StatefulWidget {
  const _SpreadImage({
    required this.imageUrl,
    required this.imageProvider,
    required this.raw,
    required this.half,
    required this.rotateWide,
    required this.rotateWideInvert,
    required this.fit,
    required this.alignment,
    required this.onPageWide,
    required this.onNaturalSize,
    required this.naturalSize,

    required this.sharpen,
  });

  final String imageUrl;
  final ImageProvider imageProvider;
  final PageSharpen sharpen;
  final int raw;
  final PageHalf half;
  final bool rotateWide;
  final bool rotateWideInvert;
  final BoxFit fit;
  final Alignment alignment;
  final void Function(int raw, bool isWide) onPageWide;
  final void Function(int raw, Size natural) onNaturalSize;
  final bool naturalSize;

  @override
  State<_SpreadImage> createState() => _SpreadImageState();
}

class _SpreadImageState extends State<_SpreadImage> {
  ImageStream? _stream;
  late final ImageStreamListener _listener = ImageStreamListener(
    _onImage,
    onError: _ignoreImageError,
  );
  bool _isWide = false;

  /// Whether this page has been drawn: a change of sharpening or cropping
  /// then keeps it until the new version is ready.
  bool _shown = false;

  /// The page's decoded size and cache key, for Auto sharpening.
  Size? _pixels;
  Object? _pageKey;

  // The actual Image widget presents its own retry UI.
  void _ignoreImageError(Object error, StackTrace? stack) {}

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(_SpreadImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl) _shown = false;
    if (oldWidget.imageProvider != widget.imageProvider) _resolve();
  }

  // The page's size is read once, then the stream is let go: a sharpened
  // page does not keep its plain copy in memory. Resolving is a cache hit
  // (imageBuilder already decoded it), and a page seen lately needs none.
  void _resolve() {
    final configuration = createLocalImageConfiguration(context);
    final key = pageKeyNow(widget.imageProvider, configuration);
    if (key == null) {
      // A key that is not known at once: listen on, as a stream is the only
      // way to tell the same page from a new one.
      final stream = widget.imageProvider.resolve(configuration);
      if (stream.key == _stream?.key) return;
      _stop();
      _pageKey = null;
      _pixels = null;
      _stream = stream..addListener(_listener);
      return;
    }
    if (key == _pageKey && (_stream != null || _pixels != null)) return;
    _stop();
    _pageKey = key;
    _pixels = null;
    final seen = seenPageSize(key);
    if (seen != null) {
      _apply(seen, synchronous: true);
      return;
    }
    _stream = widget.imageProvider.resolve(configuration)
      ..addListener(_listener);
  }

  void _stop() {
    _stream?.removeListener(_listener);
    _stream = null;
  }

  void _onImage(ImageInfo info, bool synchronousCall) {
    final pixels = Size(
      info.image.width.toDouble(),
      info.image.height.toDouble(),
    );
    info.dispose();
    if (_pageKey != null) _stop();
    _apply(pixels, synchronous: synchronousCall);
  }

  void _apply(Size pixels, {required bool synchronous}) {
    final wide = pixels.width > pixels.height;
    // Rotating a wide page swaps its axes, so report the size as drawn.
    final natural = widget.rotateWide && wide ? pixels.flipped : pixels;
    // Only full-page slots drive wide-detection; a half is already known wide.
    if (widget.half == PageHalf.full) {
      widget.onPageWide(widget.raw, wide);
      widget.onNaturalSize(widget.raw, natural);
    }
    rememberPageSize(_pageKey, pixels);
    final resize = pixels != _pixels && widget.sharpen == PageSharpen.auto;
    if (wide == _isWide && !resize) {
      _pixels = pixels;
      return;
    }
    if (synchronous) {
      _isWide = wide;
      _pixels = pixels;
    } else if (mounted) {
      setState(() {
        _isWide = wide;
        _pixels = pixels;
      });
    }
  }

  /// How much Auto sees this page enlarged in [slot]: screen pixels per
  /// page pixel, as the page is laid out.
  double? _scale(BoxConstraints slot) {
    final pixels = _pixels;
    if (pixels == null || pixels.isEmpty) return null;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    // Original size draws one page pixel per point.
    if (widget.naturalSize) return dpr;
    final half = widget.half != PageHalf.full;
    var page = half ? Size(pixels.width / 2, pixels.height) : pixels;
    if (!half && widget.rotateWide && _isWide) page = page.flipped;
    final box = slot.biggest;
    if (!box.isFinite || box.isEmpty) return null;
    final shown = applyBoxFit(
      half ? BoxFit.contain : widget.fit,
      page,
      box,
    ).destination;
    return shown.width * dpr / page.width;
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.sharpen != PageSharpen.auto) return _page(widget.sharpen);
    return LayoutBuilder(
      builder: (context, slot) {
        final scale = _scale(slot);
        return _page(
          shownSharpen(PageSharpen.auto, scale),
          measured: scale != null,
        );
      },
    );
  }

  /// [measured] is false while Auto does not know the page's size.
  Widget _page(PageSharpen sharpen, {bool measured = true}) {
    if (widget.half != PageHalf.full) {
      final alignment = widget.half == PageHalf.left
          ? Alignment.centerLeft
          : Alignment.centerRight;
      return _image(
        sharpen,
        measured: measured,
        place: (page) => FittedBox(
          fit: BoxFit.contain,
          child: ClipRect(
            child: Align(alignment: alignment, widthFactor: 0.5, child: page),
          ),
        ),
      );
    }

    // Original size overflows the slot on purpose; the viewport clips per-page
    // and its zoom pans the overflow.
    Widget natural(Widget page) => widget.naturalSize
        ? OverflowBox(
            minWidth: 0,
            minHeight: 0,
            maxWidth: double.infinity,
            maxHeight: double.infinity,
            alignment: widget.alignment,
            child: page,
          )
        : page;
    final rotated = widget.rotateWide && _isWide;
    final image = _image(
      sharpen,
      measured: measured,
      fit: widget.naturalSize ? null : widget.fit,
      place: rotated
          ? (page) => RotatedBox(
              quarterTurns: widget.rotateWideInvert ? -1 : 1,
              child: natural(page),
            )
          : natural,
    );
    if (rotated) return image;
    if (widget.naturalSize) return image;
    return PageTranslationOverlay(
      imageUrl: widget.imageUrl,
      imageProvider: widget.imageProvider,
      fit: widget.fit,
      alignment: widget.alignment,
      child: image,
    );
  }

  /// The page once it can be drawn, laid out by [place]; until then its
  /// loading sign, so decoding never looks like an empty screen.
  Widget _image(
    PageSharpen sharpen, {
    required bool measured,
    required Widget Function(Widget page) place,
    BoxFit? fit,
  }) {
    final image = sharpenedPage(widget.imageProvider, sharpen);
    void report({required bool drawn, required bool shown}) =>
        reportPageSharpness(
          context,
          widget.imageUrl,
          level: measured ? sharpen : null,
          image: image,
          drawn: drawn,
          shown: shown,
        );
    return Image(
      image: image,
      // Turning sharpening on or off keeps the page until the new one is ready.
      gaplessPlayback: true,
      fit: fit,
      alignment: widget.alignment,
      frameBuilder: (context, page, frame, wasSynchronouslyLoaded) {
        report(drawn: frame != null || wasSynchronouslyLoaded, shown: _shown);
        if (frame == null && !wasSynchronouslyLoaded && !_shown) {
          return Center(child: ReaderPageLoader(pageNumber: widget.raw + 1));
        }
        _shown = true;
        return place(page);
      },
      errorBuilder: (context, _, _) {
        report(drawn: false, shown: false);
        return readerPageRetry(context, () async {
          _stop();
          _pageKey = null;
          await widget.imageProvider.evict();
          if (mounted) {
            _resolve();
            _shown = false;
            setState(() => _attempt++);
          }
        });
      },
      key: ValueKey(_attempt),
    );
  }

  int _attempt = 0;
}
