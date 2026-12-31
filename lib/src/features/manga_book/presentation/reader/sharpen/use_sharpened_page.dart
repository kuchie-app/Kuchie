// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

import '../../../../../constants/enum.dart';
import 'sharpened_image_provider.dart';

typedef SharpenedPage = ({ImageProvider image, PageSharpen? level});

/// [page] as the reader shows it at [level]. For Auto the page's pixel size
/// is read from its own decode (the one that shows it, so nothing is decoded
/// twice) and [scaleOf] turns it into how much the page is enlarged; until
/// then the page shows as it is and the level is null.
SharpenedPage useSharpenedPage(
  ImageProvider page,
  PageSharpen level, {
  required double Function(Size pixels) scaleOf,
}) => use(_SharpenedPageHook(page, level, scaleOf));

class _SharpenedPageHook extends Hook<SharpenedPage> {
  const _SharpenedPageHook(this.page, this.level, this.scaleOf);

  final ImageProvider page;
  final PageSharpen level;
  final double Function(Size pixels) scaleOf;

  @override
  _SharpenedPageHookState createState() => _SharpenedPageHookState();
}

class _SharpenedPageHookState
    extends HookState<SharpenedPage, _SharpenedPageHook> {
  Object? _key;
  Size? _pixels;
  ImageStream? _stream;
  ImageStreamListener? _listener;

  @override
  SharpenedPage build(BuildContext context) {
    if (hook.level != PageSharpen.auto) {
      _stop();
      _key = null;
      return (image: sharpenedPage(hook.page, hook.level), level: hook.level);
    }
    final configuration = createLocalImageConfiguration(context);
    final key = pageKeyNow(hook.page, configuration);
    if (key == null || key != _key) {
      _stop();
      _key = key;
      _pixels = seenPageSize(key);
      if (key != null && _pixels == null) _measure(configuration);
    }
    final pixels = _pixels;
    if (pixels == null) return (image: hook.page, level: null);
    final level = shownSharpen(PageSharpen.auto, hook.scaleOf(pixels));
    return (image: sharpenedPage(hook.page, level), level: level);
  }

  void _measure(ImageConfiguration configuration) {
    final key = _key;
    final stream = hook.page.resolve(configuration);
    final listener = ImageStreamListener(
      (info, synchronousCall) {
        final pixels = Size(
          info.image.width.toDouble(),
          info.image.height.toDouble(),
        );
        info.dispose();
        _stop();
        rememberPageSize(key, pixels);
        if (key != _key) return;
        // A page already decoded answers during build: no rebuild needed.
        if (synchronousCall) {
          _pixels = pixels;
        } else {
          setState(() => _pixels = pixels);
        }
      },
      // The page shows its own error; it is simply not sharpened.
      onError: (_, _) => _stop(),
    );
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  void _stop() {
    final listener = _listener;
    if (listener != null) _stream?.removeListener(listener);
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() => _stop();
}
