// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:flutter/foundation.dart'
    show Factory, defaultTargetPlatform, kIsWeb, listEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/theme/brand.dart';
import '../../../../../../widgets/ios/apple_glass_capability.dart';
import '../../../../../../widgets/ios/route_glass_view.dart';

const _viewType = 'kuchie/apple_liquid_glass/reader_slider';

class AppleGlassReaderSlider extends StatelessWidget {
  const AppleGlassReaderSlider({
    super.key,
    required this.currentIndex,
    required this.pageCount,
    required this.reversed,
    required this.onChanged,
    required this.fallback,
    this.shade,
    this.vertical = false,
    this.percent = false,
    this.marks = const [],
    this.onMark,
  });

  /// The bookmarked pages, drawn on the bar. A tap on one calls [onMark]
  /// instead of [onChanged].
  final List<int> marks;
  final ValueChanged<int>? onMark;

  /// Reads as percents of a book, from 0, instead of page numbers.
  final bool percent;

  final int currentIndex;
  final int pageCount;
  final bool reversed;
  final ValueChanged<int> onChanged;
  final Widget fallback;

  /// A column bar, first page at the top, for the reader's side seek bar.
  final bool vertical;

  /// Keeps the glass this colour whatever lies behind it.
  final Color? shade;

  @override
  Widget build(BuildContext context) {
    if (pageCount < 1) return const SizedBox.shrink();
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.iOS ||
        !appleGlassEnabled(context)) {
      return fallback;
    }
    return _NativeReaderSlider(
      index: currentIndex.clamp(0, pageCount - 1),
      count: pageCount,
      reversed: reversed,
      locale: Localizations.localeOf(context).toLanguageTag(),
      onChanged: onChanged,
      shade: shade,
      vertical: vertical,
      percent: percent,
      marks: onMark == null ? const [] : marks,
      onMark: onMark,
    );
  }
}

class _NativeReaderSlider extends StatefulWidget {
  const _NativeReaderSlider({
    required this.index,
    required this.count,
    required this.reversed,
    required this.locale,
    required this.onChanged,
    required this.shade,
    required this.vertical,
    required this.percent,
    required this.marks,
    required this.onMark,
  });

  final List<int> marks;
  final ValueChanged<int>? onMark;
  final bool percent;
  final bool vertical;
  final int index;
  final int count;
  final bool reversed;
  final String locale;
  final Color? shade;
  final ValueChanged<int> onChanged;

  @override
  State<_NativeReaderSlider> createState() => _NativeReaderSliderState();
}

class _NativeReaderSliderState extends State<_NativeReaderSlider> {
  MethodChannel? _channel;

  Map<String, Object> get _configuration => {
    'index': widget.index,
    'count': widget.count,
    'reversed': widget.reversed,
    'locale': widget.locale,
    'pageLabel': context.l10n.page(0).replaceFirst('0', '%@'),
    if (widget.shade != null) 'shade': widget.shade!.toARGB32(),
    if (widget.vertical) 'vertical': true,
    if (widget.percent) 'percent': true,
    if (widget.marks.isNotEmpty) 'marks': widget.marks,
    'tint': _trackColor(Theme.of(context).colorScheme).toARGB32(),
  };

  // The slider sits on dark glass; lift light-theme accents so the track reads.
  static Color _trackColor(ColorScheme scheme) =>
      scheme.brightness == Brightness.dark
      ? scheme.primary
      : Color.lerp(scheme.primary, OnImage.text, .45)!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update();
  }

  void _created(int id) {
    if (!mounted) return;
    _channel = MethodChannel('$_viewType/$id')
      ..setMethodCallHandler((call) async {
        if (call.method != 'seek' && call.method != 'mark') {
          throw MissingPluginException();
        }
        final index = call.arguments;
        if (mounted && index is int && index >= 0 && index < widget.count) {
          call.method == 'mark'
              ? widget.onMark?.call(index)
              : widget.onChanged(index);
        }
      });
    _update();
  }

  void _update() =>
      unawaited(_channel?.invokeMethod<void>('update', _configuration));

  @override
  void didUpdateWidget(_NativeReaderSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index != oldWidget.index ||
        widget.count != oldWidget.count ||
        widget.reversed != oldWidget.reversed ||
        widget.locale != oldWidget.locale ||
        !listEquals(widget.marks, oldWidget.marks)) {
      _update();
    }
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: widget.vertical ? 46 : null,
    height: widget.vertical ? null : 46,
    child: RouteGlassView(
      child: UiKitView(
        // The axis is fixed when the native view is made.
        key: ValueKey(widget.vertical),
        viewType: _viewType,
        layoutDirection: TextDirection.ltr,
        gestureBlockingPolicy: UiKitViewGestureBlockingPolicy.doNotBlockGesture,
        creationParams: _configuration,
        creationParamsCodec: const StandardMessageCodec(),
        onPlatformViewCreated: _created,
        gestureRecognizers: {
          Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
        },
      ),
    ),
  );
}
