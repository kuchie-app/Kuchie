// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show
        Factory,
        ValueListenable,
        defaultTargetPlatform,
        kIsWeb,
        listEquals,
        setEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../utils/extensions/custom_extensions.dart';
import 'apple_glass_capability.dart';
import 'route_glass_view.dart';

const _viewType = 'kuchie/apple_glass_segments/control';

class AppleGlassSegments extends StatelessWidget
    implements PreferredSizeWidget {
  const AppleGlassSegments({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onSelected,
    required this.fallback,
    this.symbols = const [],
    this.counts = const [],
    this.alertCounts = false,
    this.actionIndices = const {},
    this.scrollable = false,
    this.position,
    this.selectedColor,
    this.margin = 16,
    this.hug,
    this.upright = false,
    this.away,
  });

  /// Slides the control away while true, under the bar above it. It keeps its
  /// room, and lets touches through to what shows there.
  final ValueListenable<bool>? away;

  /// One below the other as [symbols] alone, 48pt each; [labels] are read
  /// aloud.
  final bool upright;

  /// Room left and right of the control.
  final double margin;

  /// Only as wide as its labels, in the middle. Defaults to a phone on its
  /// side.
  final bool? hug;

  final List<String> labels;
  final List<String> symbols;

  /// Colours the selected label; null keeps it like the others.
  final Color? selectedColor;

  /// A count shown in a small pill beside each label; null shows none.
  final List<int?> counts;

  /// [counts] as iOS notification badges (white on red), for something
  /// waiting, such as extension updates; otherwise a quiet grey pill.
  final bool alertCounts;
  final Set<int> actionIndices;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final PreferredSizeWidget fallback;
  final bool scrollable;

  /// Where the selection sits while the pages are swiped, in segments: 1.4
  /// is 40% of the way from the second segment to the third. Pass the
  /// [TabController.animation] of a swipeable pager, so the selection
  /// follows the finger instead of jumping once the swipe ends.
  final Animation<double>? position;

  @override
  Size get preferredSize => fallback.preferredSize;

  @override
  Widget build(BuildContext context) {
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.iOS ||
        !appleGlassEnabled(context) ||
        MediaQuery.textScalerOf(context).scale(14) > 18) {
      return fallback;
    }
    final bar = SizedBox(
      width: upright ? 48 : null,
      height: upright ? 48.0 * labels.length : preferredSize.height,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: upright ? 2 : margin,
          vertical: 2,
        ),
        child: _NativeSegments(
          key: ValueKey((scrollable, upright)),
          upright: upright,
          labels: labels,
          symbols: symbols,
          counts: counts,
          alertCounts: alertCounts,
          actionIndices: actionIndices,
          selectedIndex: selectedIndex,
          onSelected: onSelected,
          scrollable: scrollable,
          position: position,
          dark: Theme.of(context).brightness == Brightness.dark,
          direction: Directionality.of(context),
          reduceMotion: MediaQuery.disableAnimationsOf(context),
          selectedColor: selectedColor,
          away: away,
        ),
      ),
    );
    if (upright || !(hug ?? context.isLandscapePhone)) return bar;
    // Only as wide as its labels, in the middle of the wide screen.
    return Align(
      widthFactor: 1,
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: _naturalWidth() + margin * 2),
        child: bar,
      ),
    );
  }

  /// The room the native control takes for its labels and counts.
  double _naturalWidth() {
    final painter = TextPainter(textDirection: TextDirection.ltr);
    double measure(String text, double size) {
      painter
        ..text = TextSpan(
          text: text,
          style: TextStyle(fontSize: size, fontWeight: FontWeight.w600),
        )
        ..layout();
      return painter.width;
    }

    final widths = [
      for (final (index, label) in labels.indexed)
        math.max(
          64.0,
          measure(label, 15) +
              29 +
              switch (counts.elementAtOrNull(index)) {
                final count? when alertCounts =>
                  math.max(
                        18,
                        measure(count > 99 ? '99+' : '$count', 12) + 10,
                      ) +
                      6,
                final count? => math.max(22, measure('$count', 13) + 14) + 6,
                null => 0,
              } +
              (symbols.length > index ? 24 : 0),
        ),
    ];
    painter.dispose();
    return scrollable
        ? widths.fold(0.0, (sum, width) => sum + width)
        : math.max(120.0, widths.reduce(math.max)) * widths.length;
  }
}

class _NativeSegments extends StatefulWidget {
  const _NativeSegments({
    super.key,
    required this.upright,
    required this.labels,
    required this.symbols,
    required this.counts,
    required this.alertCounts,
    required this.actionIndices,
    required this.selectedIndex,
    required this.onSelected,
    required this.scrollable,
    required this.position,
    required this.dark,
    required this.direction,
    required this.reduceMotion,
    required this.selectedColor,
    required this.away,
  });

  final ValueListenable<bool>? away;

  final bool upright;

  final Color? selectedColor;

  final Animation<double>? position;

  final List<String> labels;
  final List<String> symbols;
  final List<int?> counts;
  final bool alertCounts;
  final Set<int> actionIndices;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final bool scrollable;
  final bool dark;
  final TextDirection direction;
  final bool reduceMotion;

  Map<String, Object> get configuration => {
    if (upright) 'upright': true,
    'labels': labels,
    'symbols': symbols,
    'counts': [for (final count in counts) count ?? -1],
    'alertCounts': alertCounts,
    'actionIndices': actionIndices.toList(),
    'selectedIndex': selectedIndex,
    'scrollable': scrollable,
    'dark': dark,
    'rtl': direction == TextDirection.rtl,
    'reduceMotion': reduceMotion,
    'selectedColor': ?selectedColor?.toARGB32(),
  };

  @override
  State<_NativeSegments> createState() => _NativeSegmentsState();
}

class _NativeSegmentsState extends State<_NativeSegments> {
  MethodChannel? _channel;
  double? _sentPosition;

  @override
  void initState() {
    super.initState();
    widget.position?.addListener(_onPosition);
    widget.away?.addListener(_onAway);
  }

  void _onAway() => unawaited(_invoke('away', widget.away?.value ?? false));

  /// Moves the native selection with the swipe, one message per change.
  void _onPosition() {
    final position = widget.position?.value;
    if (position == null || _channel == null) return;
    if (_sentPosition case final sent? when (position - sent).abs() < .002) {
      return;
    }
    _sentPosition = position;
    unawaited(_invoke('position', position));
  }

  Future<void> _invoke(String method, Object? arguments) async {
    try {
      await _channel?.invokeMethod<void>(method, arguments);
    } on MissingPluginException {
      // The native view can be released while a message is in flight.
    }
  }

  void _onCreated(int id) {
    _channel = MethodChannel('$_viewType/$id')
      ..setMethodCallHandler((call) async {
        if (call.method != 'select') throw MissingPluginException();
        final index = call.arguments;
        if (mounted &&
            index is int &&
            index >= 0 &&
            index < widget.labels.length) {
          widget.onSelected(index);
        }
      });
    unawaited(_updateNative());
    if (widget.away?.value ?? false) _onAway();
  }

  Future<void> _updateNative() => _invoke('update', widget.configuration);

  @override
  void didUpdateWidget(_NativeSegments oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.position != widget.position) {
      oldWidget.position?.removeListener(_onPosition);
      widget.position?.addListener(_onPosition);
    }
    if (oldWidget.away != widget.away) {
      oldWidget.away?.removeListener(_onAway);
      widget.away?.addListener(_onAway);
      _onAway();
    }
    if (oldWidget.selectedIndex != widget.selectedIndex ||
        oldWidget.dark != widget.dark ||
        oldWidget.selectedColor != widget.selectedColor ||
        oldWidget.direction != widget.direction ||
        oldWidget.reduceMotion != widget.reduceMotion ||
        oldWidget.alertCounts != widget.alertCounts ||
        !listEquals(oldWidget.labels, widget.labels) ||
        !setEquals(oldWidget.actionIndices, widget.actionIndices) ||
        !listEquals(oldWidget.symbols, widget.symbols) ||
        !listEquals(oldWidget.counts, widget.counts)) {
      unawaited(_updateNative());
    }
  }

  @override
  void dispose() {
    widget.position?.removeListener(_onPosition);
    widget.away?.removeListener(_onAway);
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    // The same widgets either way: others would make the native view anew.
    valueListenable: widget.away ?? const AlwaysStoppedAnimation(false),
    builder: (context, away, child) =>
        IgnorePointer(ignoring: away, child: child),
    child: RouteGlassView(
      child: UiKitView(
        viewType: _viewType,
        layoutDirection: widget.direction,
        creationParams: widget.configuration,
        creationParamsCodec: const StandardMessageCodec(),
        onPlatformViewCreated: _onCreated,
        gestureRecognizers: {
          Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
        },
      ),
    ),
  );
}
