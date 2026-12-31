import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../../../../../../../constants/enum.dart';
import '../../../../../../../utils/avif/avif_codec.dart';
import '../../../sharpen/page_sharpness.dart';
import '../../../sharpen/sharpened_image_provider.dart';
import '../../../translation/page_translation_overlay.dart';
import 'measure_size.dart';

const _stripChannel = MethodChannel('kuchie/page_strips');

bool get _hasNativeStrips =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;
int _nextStripOwner = 0;

Future<ui.Size> tallPageIntrinsicSize(String path) async {
  final buffer = avifNormalizationSupported
      ? await ui.ImmutableBuffer.fromUint8List(
          await normalizeAvifBytes(await File(path).readAsBytes()),
        )
      : await ui.ImmutableBuffer.fromFilePath(path);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      return ui.Size(descriptor.width.toDouble(), descriptor.height.toDouble());
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

/// Reuses dimensions when a seek remounts an image in the same Reader session.
class TallPageDimensionCache {
  static const _capacity = 32;
  final _sizes = <String, ({String path, FileStat stat, Size size})>{};

  Future<Size> read(String cacheKey, String path) async {
    final cached = _sizes.remove(cacheKey);
    final FileStat stat;
    final Size size;
    if (cached == null || cached.path != path) {
      // Probe the dimensions and stat concurrently when there is no cache hit.
      (stat, size) = await (
        FileStat.stat(path),
        tallPageIntrinsicSize(path),
      ).wait;
    } else {
      stat = await FileStat.stat(path);
      if (stat.type == FileSystemEntityType.file &&
          cached.stat.modified == stat.modified &&
          cached.stat.changed == stat.changed &&
          cached.stat.size == stat.size) {
        _sizes[cacheKey] = cached;
        return cached.size;
      }
      size = await tallPageIntrinsicSize(path);
    }
    if (stat.type == FileSystemEntityType.file && !size.isEmpty) {
      _sizes[cacheKey] = (path: path, stat: stat, size: size);
      if (_sizes.length > _capacity) _sizes.remove(_sizes.keys.first);
    }
    return size;
  }
}

class _StripPixels {
  const _StripPixels(this.rgba, this.width, this.height);

  final Uint8List rgba;
  final int width;
  final int height;
}

List<_StripPixels> _cutStrips((String, int) request) {
  final bytes = File(request.$1).readAsBytesSync();
  final decoded = img.decodeImage(normalizeAvifBytesSync(bytes));
  if (decoded == null) throw StateError('Cannot decode page');
  return [
    for (var y = 0; y < decoded.height; y += request.$2)
      _StripPixels(
        img
            .copyCrop(
              decoded,
              x: 0,
              y: y,
              width: decoded.width,
              height: math.min(request.$2, decoded.height - y),
            )
            .getBytes(order: img.ChannelOrder.rgba),
        decoded.width,
        math.min(request.$2, decoded.height - y),
      ),
  ];
}

/// On iPhone and iPad, pages taller than this are shown in strips even when
/// the GPU takes them whole.
const _longPageRows = 4096;

/// Rows shown as one picture: small enough that copying it, handing it to the
/// GPU and sharpening it never fills a frame, and that only what is near the
/// screen stays in memory.
const _stripRows = 1024;

class _TallPageSource {
  _TallPageSource(this.path, this.cacheKey, this.size, int limit)
    : stripHeight = math.min(limit, _stripRows),
      fitsGpu = size.height <= limit;

  final String path;
  final String cacheKey;
  final ui.Size size;
  final int stripHeight;

  /// Whether the page could also be shown whole.
  final bool fitsGpu;

  /// Set when the system cannot cut a page that [fitsGpu]: it shows whole,
  /// which is far lighter than cutting it in Dart.
  final showWhole = ValueNotifier(false);
  final String owner = '${_nextStripOwner++}';
  Future<List<_StripPixels>>? _fallback;
  final _decodedStrips = <int>{};
  bool _nativeFailed = false;
  bool _disposed = false;

  int get count => (size.height / stripHeight).ceil();
  int heightAt(int index) =>
      math.min(stripHeight, size.height.toInt() - index * stripHeight);

  Future<_StripPixels> pixels(int index) async {
    if (_disposed) throw StateError('Page has been released');
    if (_hasNativeStrips && !_nativeFailed) {
      try {
        final result = await _stripChannel
            .invokeMapMethod<String, dynamic>('decodeStrip', {
              'path': path,
              'owner': owner,
              'top': index * stripHeight,
              'height': heightAt(index),
            });
        final pixels = _StripPixels(
          result!['rgba'] as Uint8List,
          result['width'] as int,
          result['height'] as int,
        );
        if (pixels.width != size.width ||
            pixels.height != heightAt(index) ||
            pixels.rgba.length != pixels.width * pixels.height * 4) {
          throw StateError('Invalid strip dimensions');
        }
        _decodedStrips.add(index);
        if (_decodedStrips.length == count) releaseNative();
        return pixels;
      } catch (_) {
        _nativeFailed = true;
        releaseNative();
      }
    }
    if (_disposed) throw StateError('Page has been released');
    if (fitsGpu) {
      showWhole.value = true;
      throw StateError('The system cannot cut this page');
    }
    final strips = await (_fallback ??= compute(_cutStrips, (
      path,
      stripHeight,
    )));
    return strips[index];
  }

  /// Between strips Android keeps the page open, and iOS the rows it decoded
  /// last. Both take it up again when another strip is asked for.
  void releaseNative() {
    if (!_hasNativeStrips) return;
    unawaited(
      _stripChannel
          .invokeMethod<void>('release', {'path': path, 'owner': owner})
          .catchError((Object _) {}),
    );
  }

  void dispose() {
    _disposed = true;
    _fallback = null;
    releaseNative();
  }
}

@immutable
class _StripImageProvider extends ImageProvider<_StripImageProvider> {
  const _StripImageProvider(this.source, this.index);

  final _TallPageSource source;
  final int index;

  @override
  Future<_StripImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _StripImageProvider key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(evictOnError(key, key._load()));

  Future<ImageInfo> _load() async {
    final pixels = await source.pixels(index);
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      pixels.rgba,
      pixels.width,
      pixels.height,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    return ImageInfo(image: await completer.future);
  }

  @override
  bool operator ==(Object other) =>
      other is _StripImageProvider &&
      source.cacheKey == other.source.cacheKey &&
      source.stripHeight == other.source.stripHeight &&
      index == other.index;

  @override
  int get hashCode => Object.hash(source.cacheKey, index, source.stripHeight);
}

class TallPageImage extends HookWidget {
  const TallPageImage({
    super.key,
    required this.cacheKey,
    this.pageUrl,
    required this.probe,
    required this.limit,
    required this.crossAxisExtent,
    required this.horizontal,
    required this.naturalSize,
    required this.placeholder,
    required this.stripLoading,
    required this.onSize,
    this.sharpen = PageSharpen.off,
    this.splitLongPages = false,
    this.screensAhead = 1,
    required this.fallback,
  });

  final String cacheKey;

  /// The page's address in its chapter, for its translation.
  final String? pageUrl;
  final Future<({String path, Size size})> Function() probe;
  final int limit;
  final double crossAxisExtent;
  final bool horizontal;
  final bool naturalSize;
  final Widget placeholder;

  /// Shown over strips that are on screen before they are decoded.
  final Widget stripLoading;
  final ValueChanged<Size> onSize;
  final PageSharpen sharpen;

  /// On iPhone and iPad, also cuts pages the GPU takes whole once they are
  /// several screens tall.
  final bool splitLongPages;

  /// How far before and after the screen strips are kept, in screens.
  final double screensAhead;
  final Widget fallback;

  @override
  Widget build(BuildContext context) {
    final cutAbove =
        splitLongPages && defaultTargetPlatform == TargetPlatform.iOS
        ? math.min(limit, _longPageRows)
        : limit;
    final future = useMemoized(() async {
      final (:path, :size) = await probe();
      return size.height > cutAbove
          ? _TallPageSource(path, cacheKey, size, limit)
          : null;
    }, [cacheKey, limit, cutAbove]);
    useEffect(() {
      return () {
        unawaited(
          future.then((source) => source?.dispose()).catchError((Object _) {}),
        );
      };
    }, [future]);
    final snapshot = useFuture(future);
    final ready = useState(false);
    useEffect(() {
      ready.value = false;
      return null;
    }, [future]);
    final done = snapshot.connectionState == ConnectionState.done;
    final source = done ? snapshot.data : null;
    useListenable(source?.showWhole);
    if (!done) return placeholder;
    if (source == null || source.showWhole.value) return fallback;
    final width = horizontal
        ? (naturalSize
                  ? math.min(crossAxisExtent, source.size.height)
                  : crossAxisExtent) *
              source.size.width /
              source.size.height
        : naturalSize
        ? math.min(crossAxisExtent, source.size.width)
        : crossAxisExtent;
    // Strips keep the page's full width, so the whole page's enlargement
    // sets Auto's level.
    final scale =
        width * MediaQuery.devicePixelRatioOf(context) / source.size.width;
    // A page much wider than the screen is decoded at the screen's width
    // when it shows whole: lighter and cleaner than shrinking its strips.
    if (source.fitsGpu && scale < 0.9) return fallback;
    final level = shownSharpen(sharpen, scale);
    final child = Stack(
      children: [
        Opacity(
          opacity: ready.value ? 1 : 0,
          child: PageTranslationOverlay(
            // The address, as for a page shown whole or translated ahead.
            imageUrl: pageUrl ?? cacheKey,
            pageUrl: pageUrl,
            filePath: source.path,
            fit: BoxFit.fill,
            child: _StripColumn(
              page: pageUrl ?? cacheKey,
              source: source,
              width: width,
              level: level,
              screensAhead: screensAhead,
              loading: ready.value ? stripLoading : null,
              onFrame: () {
                if (!ready.value && context.mounted) ready.value = true;
              },
            ),
          ),
        ),
        if (!ready.value) Positioned.fill(child: placeholder),
      ],
    );
    // The column has the page's real size from the start.
    return Center(
      child: MeasureSize(onChange: onSize, child: child),
    );
  }
}

/// The page's strips under one another. Only those near the screen are
/// loaded, and one check per scrolled frame finds them for the whole page.
class _StripColumn extends StatefulWidget {
  const _StripColumn({
    required this.page,
    required this.source,
    required this.width,
    required this.level,
    required this.screensAhead,
    required this.loading,
    required this.onFrame,
  });

  /// The page's address, for the reader's sharpness sign.
  final String page;
  final _TallPageSource source;
  final double width;
  final PageSharpen level;
  final double screensAhead;

  /// Shown once over the near strips that have no picture yet.
  final Widget? loading;
  final VoidCallback onFrame;

  @override
  State<_StripColumn> createState() => _StripColumnState();
}

class _StripColumnState extends State<_StripColumn> {
  ScrollPosition? _position;
  bool _scheduled = false;

  /// The near strips: from the first up to, not including, the second.
  (int, int) _near = (0, 0);

  /// Near strips with a picture. Changing the sharpening keeps it until the
  /// new version is there.
  final _shown = <int>{};

  /// Those of them whose picture is at the level asked for now.
  final _current = <int>{};

  double get _stripExtent =>
      widget.width * widget.source.stripHeight / widget.source.size.width;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (_position != position) {
      _position?.removeListener(_schedule);
      _position = position;
      position?.addListener(_schedule);
    }
  }

  @override
  void didUpdateWidget(_StripColumn oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.level != widget.level) _current.clear();
  }

  void _schedule() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted) _findNear();
    });
  }

  void _findNear() {
    final box = context.findRenderObject();
    final viewport = box == null ? null : RenderAbstractViewport.maybeOf(box);
    final position = _position;
    if (box is! RenderBox ||
        !box.hasSize ||
        viewport == null ||
        position == null) {
      return;
    }
    final view = position.viewportDimension;
    final margin = view * widget.screensAhead;
    // The near part of the scroll, measured from where the page starts.
    var from =
        position.pixels - margin - viewport.getOffsetToReveal(box, 0).offset;
    var to = from + view + margin * 2;
    final count = widget.source.count;
    var near = (0, 0);
    if (position.axis == Axis.horizontal) {
      if (to >= 0 && from <= box.size.width) near = (0, count);
    } else {
      if (position.axisDirection == AxisDirection.up) {
        (from, to) = (box.size.height - to, box.size.height - from);
      }
      final first = (from / _stripExtent).floor().clamp(0, count);
      final end = ((to / _stripExtent).floor() + 1).clamp(0, count);
      if (first < end) near = (first, end);
    }
    if (near == _near) return;
    setState(() {
      _near = near;
      bool away(int i) => i < near.$1 || i >= near.$2;
      _shown.removeWhere(away);
      _current.removeWhere(away);
    });
    if (near == (0, 0)) widget.source.releaseNative();
  }

  void _onPicture(int index) {
    if (_shown.contains(index) && _current.contains(index)) return;
    final level = widget.level;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || index < _near.$1 || index >= _near.$2) return;
      final first = _shown.add(index);
      final current = level == widget.level && _current.add(index);
      if (first || current) setState(() {});
      widget.onFrame();
    });
  }

  @override
  void dispose() {
    _position?.removeListener(_schedule);
    super.dispose();
  }

  Widget _strip(int index) => Image(
    image: sharpenedPage(
      _StripImageProvider(widget.source, index),
      widget.level,
    ),
    fit: BoxFit.fill,
    gaplessPlayback: true,
    frameBuilder: (context, child, frame, sync) {
      if (frame != null || sync) _onPicture(index);
      return child;
    },
    errorBuilder: (context, error, stack) {
      _onPicture(index);
      return widget.source.fitsGpu
          ? const SizedBox.expand()
          : const Center(child: Icon(Icons.broken_image_outlined));
    },
  );

  @override
  Widget build(BuildContext context) {
    _schedule();
    final source = widget.source;
    final (first, end) = _near;
    double extentOf(int index) =>
        widget.width * source.heightAt(index) / source.size.width;
    if (first < end) {
      reportPageSharpness(
        context,
        widget.page,
        level: widget.level,
        image: sharpenedPage(_StripImageProvider(source, first), widget.level),
        // Strips still to come say so themselves, further down the page.
        drawn: _shown.isNotEmpty && _current.length == _shown.length,
        shown: _shown.isNotEmpty,
      );
    }
    // The first run of near strips without a picture gets the loading sign.
    int? missing;
    var missingExtent = 0.0;
    for (var i = first; i < end; i++) {
      if (!_shown.contains(i)) {
        missing ??= i;
        missingExtent += extentOf(i);
      } else if (missing != null) {
        break;
      }
    }
    return SizedBox(
      width: widget.width,
      child: Stack(
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < source.count; i++)
                SizedBox(
                  width: widget.width,
                  height: extentOf(i),
                  child: i >= first && i < end ? _strip(i) : null,
                ),
            ],
          ),
          if (widget.loading case final loading? when missing != null)
            Positioned(
              left: 0,
              right: 0,
              top: missing * _stripExtent,
              height: missingExtent,
              child: loading,
            ),
        ],
      ),
    );
  }
}
