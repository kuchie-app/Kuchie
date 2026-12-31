// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../utils/motion/reduce_motion.dart';

/// A cover filling its box, blurred, for behind a title.
///
/// The blur is drawn once into a small picture. An ImageFiltered would be
/// blurred again for every frame of a scroll: Impeller keeps no layers, with
/// or without a RepaintBoundary, and on an iPhone 8 or older that is most of
/// a frame's time.
class BlurredCover extends StatefulWidget {
  const BlurredCover({super.key, required this.image, this.grey = false});

  final ImageProvider image;

  /// Without its colours, for the themes that have none.
  final bool grey;

  static const sigma = 18.0;

  /// The picture's pixels per point. Nothing finer is left after the blur.
  static const _scale = .25;

  /// Wide enough to decode a cover for this.
  static const decodeWidth = 240;

  static const _greyFilter = ColorFilter.matrix(<double>[
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0, 0, 0, 1, 0,
  ]);

  @override
  State<BlurredCover> createState() => _BlurredCoverState();
}

class _BlurredCoverState extends State<BlurredCover> {
  ImageStream? _stream;
  late final _listener = ImageStreamListener(
    _onImage,
    // The page has its own colour behind this.
    onError: (_, _) {},
  );
  ImageInfo? _cover;
  bool _fade = false;

  ui.Image? _blurred;
  Size? _size;
  bool? _grey;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(BlurredCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image != widget.image) _resolve();
  }

  void _resolve() {
    final stream = widget.image.resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = stream..addListener(_listener);
  }

  void _onImage(ImageInfo cover, bool now) {
    void take() {
      // A cover that was already there does not fade in.
      if (_cover == null) _fade = !now;
      _cover?.dispose();
      _cover = cover;
      _forgetBlurred();
    }

    now ? take() : setState(take);
  }

  void _forgetBlurred() {
    _blurred?.dispose();
    _blurred = null;
  }

  ui.Image? _blur(Size size) {
    final cover = _cover;
    if (cover == null || size.isEmpty || !size.isFinite) return null;
    if (_blurred != null && _size == size && _grey == widget.grey) {
      return _blurred;
    }
    _forgetBlurred();
    _size = size;
    _grey = widget.grey;
    final width = (size.width * BlurredCover._scale).ceil();
    final height = (size.height * BlurredCover._scale).ceil();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..scale(width / size.width, height / size.height)
      ..clipRect(Offset.zero & size)
      ..saveLayer(
        null,
        Paint()
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: BlurredCover.sigma,
            sigmaY: BlurredCover.sigma,
          ),
      );
    paintImage(
      canvas: canvas,
      rect: Offset.zero & size,
      image: cover.image,
      fit: BoxFit.cover,
      colorFilter: widget.grey ? BlurredCover._greyFilter : null,
    );
    canvas.restore();
    final picture = recorder.endRecording();
    _blurred = picture.toImageSync(width, height);
    picture.dispose();
    return _blurred;
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _cover?.dispose();
    _forgetBlurred();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final blurred = _blur(constraints.biggest);
      if (blurred == null) return const SizedBox.expand();
      Widget picture(double opacity) => RawImage(
        image: blurred,
        width: double.infinity,
        height: double.infinity,
        fit: BoxFit.fill,
        opacity: opacity < 1 ? AlwaysStoppedAnimation(opacity) : null,
      );
      if (!_fade || context.reduceMotion) return picture(1);
      return TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 150),
        builder: (context, opacity, _) => picture(opacity),
      );
    },
  );
}
