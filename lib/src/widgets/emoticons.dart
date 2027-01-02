// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_sizes.dart';
import '../utils/extensions/custom_extensions.dart';
import 'ios/apple_glass_capability.dart';
import 'ios/apple_glass_floating_header.dart';
import 'kuchie_character_motion.dart';
import 'kuchie_face.dart';
import 'web_selection_area.dart';

class Emoticons extends StatelessWidget {
  const Emoticons({
    super.key,
    this.title,
    this.subTitle,
    this.button,
    this.iconData,
    this.illustration,
    this.face = KuchieFace.empty,
  });
  final String? title;
  final String? subTitle;
  final IconData? iconData;
  final Widget? button;
  final KuchieCharacterPhase? illustration;

  /// The text face shown without [illustration] or [iconData]. Fixed per
  /// place, so an empty screen looks the same each time it is opened.
  final String face;

  @override
  Widget build(BuildContext context) {
    final phase = illustration;
    final art = Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: phase != null
          ? KuchieCharacterMotion(phase: phase)
          : iconData != null
          ? Icon(iconData, size: context.height * .2)
          : KuchieFace(face),
    );
    final words = [
      if (title.isNotBlank)
        Text(
          title!,
          textAlign: TextAlign.center,
          style: context.textTheme.titleMedium,
          overflow: TextOverflow.ellipsis,
          maxLines: 3,
        ),
      if (subTitle.isNotBlank)
        Text(
          subTitle!,
          textAlign: TextAlign.center,
          style: context.textTheme.bodySmall,
          overflow: TextOverflow.ellipsis,
          maxLines: 3,
        ),
    ];
    final message = [
      art,
      if (words.isNotEmpty)
        Column(mainAxisSize: MainAxisSize.min, spacing: 8, children: words),
    ];
    final route = ModalRoute.of(context);
    return WebSelectionArea(
      child: _NoIntrinsicSize(
        child: LayoutBuilder(
          // Runs again with every step of the keyboard: it changes the room.
          builder: (context, constraints) => constraints.hasBoundedHeight
              ? SingleChildScrollView(
                  child: Padding(
                    padding: KEdgeInsets.a8.size,
                    child: _FaceAnchor(
                      minHeight: math.max(0, constraints.maxHeight - 16),
                      // Dialogs and sheets centre in their own box.
                      route: route is PageRoute ? route : null,
                      headerBottom: [
                        AppleGlassFloatingHeader.insetOf(context),
                        MediaQuery.paddingOf(context).top,
                        Scaffold.maybeOf(context)?.appBarMaxHeight ?? 0,
                      ].reduce(math.max),
                      barHeight: appleGlassBottomInset(context),
                      keyboard: _keyboard(context),
                      messageParts: message.length,
                      children: [...message, ?button],
                    ),
                  ),
                )
              : Padding(
                  padding: KEdgeInsets.a8.size,
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 8,
                      children: [...message, ?button],
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  /// How far down the screen the keyboard starts, and the screen's height;
  /// null while it is away. Read from the view: a Scaffold keeps it from the
  /// widgets inside.
  static _Keyboard? _keyboard(BuildContext context) {
    final view = View.of(context);
    final keyboard = view.viewInsets.bottom / view.devicePixelRatio;
    if (keyboard <= 0) return null;
    final screen = view.physicalSize.height / view.devicePixelRatio;
    return (top: screen - keyboard, screen: screen);
  }
}

typedef _Keyboard = ({double top, double screen});

/// Puts the face at the middle of the page above its bottom bar, the words
/// and buttons below it, so every empty page shows it at the same height:
/// whether the page gives Emoticons all of itself or only the room below its
/// header, and whether a button follows the title.
///
/// Where it is on the page is known only once laid out, so the place is
/// worked out at the first paint after each layout and kept while the page
/// scrolls. A box the middle of the page is not in centres the face and
/// words in itself, as before.
///
/// Above the keyboard the face and words are in the middle of what it leaves
/// of the page below the header, a button under them.
class _FaceAnchor extends MultiChildRenderObjectWidget {
  const _FaceAnchor({
    required this.minHeight,
    required this.route,
    required this.headerBottom,
    required this.barHeight,
    required this.keyboard,
    required this.messageParts,
    required super.children,
  });

  final double minHeight;
  final ModalRoute<Object?>? route;

  /// How far down the page the header reaches.
  final double headerBottom;

  /// How much of the bottom of the page the tab bar or home indicator takes.
  final double barHeight;

  final _Keyboard? keyboard;

  /// How many of the children are the face and words; the rest is a button.
  final int messageParts;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderFaceAnchor(
    minHeight: minHeight,
    route: route,
    headerBottom: headerBottom,
    barHeight: barHeight,
    keyboard: keyboard,
    messageParts: messageParts,
  );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderFaceAnchor renderObject,
  ) => renderObject
    ..minHeight = minHeight
    ..route = route
    ..headerBottom = headerBottom
    ..barHeight = barHeight
    ..keyboard = keyboard
    ..messageParts = messageParts;
}

class _FaceAnchorParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderFaceAnchor extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _FaceAnchorParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _FaceAnchorParentData> {
  _RenderFaceAnchor({
    required double minHeight,
    required ModalRoute<Object?>? route,
    required double headerBottom,
    required double barHeight,
    required _Keyboard? keyboard,
    required int messageParts,
  }) : _minHeight = minHeight,
       _route = route,
       _headerBottom = headerBottom,
       _barHeight = barHeight,
       _keyboard = keyboard,
       _messageParts = messageParts;

  static const _gap = 8.0;

  /// Set by layout; the next paint places the children on the page.
  bool _placeOnPaint = true;

  double _minHeight;
  set minHeight(double value) {
    if (value == _minHeight) return;
    _minHeight = value;
    markNeedsLayout();
  }

  ModalRoute<Object?>? _route;
  set route(ModalRoute<Object?>? value) {
    if (identical(value, _route)) return;
    _route = value;
    _replace();
  }

  double _headerBottom;
  set headerBottom(double value) {
    if (value == _headerBottom) return;
    _headerBottom = value;
    _replace();
  }

  double _barHeight;
  set barHeight(double value) {
    if (value == _barHeight) return;
    _barHeight = value;
    _replace();
  }

  _Keyboard? _keyboard;
  set keyboard(_Keyboard? value) {
    if (value == _keyboard) return;
    _keyboard = value;
    _replace();
  }

  int _messageParts;
  set messageParts(int value) {
    if (value == _messageParts) return;
    _messageParts = value;
    _replace();
  }

  void _replace() {
    _placeOnPaint = true;
    markNeedsPaint();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _FaceAnchorParentData) {
      child.parentData = _FaceAnchorParentData();
    }
  }

  double _stacked(double Function(RenderBox child) height, {int? parts}) {
    var total = 0.0;
    var left = parts ?? childCount;
    for (
      var child = firstChild;
      child != null && left > 0;
      child = childAfter(child), left--
    ) {
      if (child != firstChild) total += _gap;
      total += height(child);
    }
    return total;
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final inner = BoxConstraints(maxWidth: constraints.maxWidth);
    var widest = 0.0;
    final block = _stacked((child) {
      final size = child.getDryLayout(inner);
      widest = math.max(widest, size.width);
      return size.height;
    });
    return constraints.constrain(
      Size(
        constraints.hasBoundedWidth ? constraints.maxWidth : widest,
        math.max(_minHeight, block),
      ),
    );
  }

  @override
  void performLayout() {
    final inner = BoxConstraints(maxWidth: constraints.maxWidth);
    var widest = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      child.layout(inner, parentUsesSize: true);
      widest = math.max(widest, child.size.width);
    }
    final block = _stacked((child) => child.size.height);
    size = constraints.constrain(
      Size(
        constraints.hasBoundedWidth ? constraints.maxWidth : widest,
        math.max(_minHeight, block),
      ),
    );
    _place(math.max(0, (size.height - block) / 2));
    _placeOnPaint = true;
  }

  void _place(double top) {
    var y = top;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      (child.parentData! as _FaceAnchorParentData).offset = Offset(
        (size.width - child.size.width) / 2,
        y,
      );
      y += child.size.height + _gap;
    }
  }

  /// The page this box is drawn on, the route's content, and the area the
  /// face centres in: the [EmoticonsPageArea] around that page if there is
  /// one, else the page itself.
  (RenderBox, RenderBox)? _pages() {
    final page = _route?.subtreeContext?.findRenderObject();
    if (page is! RenderBox || !page.hasSize) return null;
    RenderObject? node = parent;
    while (node != null && !identical(node, page)) {
      node = node.parent;
    }
    if (node == null) return null;
    for (; node != null; node = node.parent) {
      if (node is _RenderPageArea && node.hasSize) return (page, node);
    }
    return (page, page);
  }

  double _top() {
    final block = _stacked((child) => child.size.height);
    final centred = math.max(0.0, (size.height - block) / 2);
    final face = firstChild;
    final pages = _pages();
    if (face == null || pages == null) return centred;
    final (page, area) = pages;
    // How far down [box] this box starts; the result is in this box again.
    double startIn(RenderBox box) =>
        MatrixUtils.transformPoint(getTransformTo(box), Offset.zero).dy;
    final header = _headerBottom - startIn(page);
    final highest = math.max(0.0, header);
    final lowest = size.height - block;
    final at = startIn(area);
    final keyboard = _keyboard;
    // The page is shorter by the keyboard; without it, it would reach here.
    final hidden = keyboard == null
        ? 0.0
        : math.max(
            0.0,
            keyboard.screen -
                area.localToGlobal(Offset(0, area.size.height)).dy,
          );
    final barTop = area.size.height + hidden - _barHeight;
    var top = barTop / 2 - face.size.height / 2 - at;
    top = math.min(top, barTop - block - at);
    if (keyboard != null) {
      // The 8 under this box counts as room too.
      final bottom = math.min(
        size.height + 8,
        keyboard.top - localToGlobal(Offset.zero).dy,
      );
      final message = _stacked(
        (child) => child.size.height,
        parts: _messageParts,
      );
      // Never below where it is without the keyboard, so it only rises with
      // it.
      top = math.min(top, (header + bottom - message) / 2);
      final last = math.min(size.height, bottom) - block;
      return top.clamp(highest, math.max(highest, last));
    }
    if (lowest < highest) return centred;
    if (top < highest || top > lowest) {
      return centred.clamp(highest, lowest);
    }
    return top;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_placeOnPaint) {
      _placeOnPaint = false;
      _place(_top());
    }
    defaultPaint(context, offset);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

/// The area every page of the app shell shares, between its top and bottom
/// bars. An empty page inside it puts the face at its middle, so a tab whose
/// header sits above its page instead of over it, as without Liquid Glass,
/// shows the face at the same height as the others.
class EmoticonsPageArea extends SingleChildRenderObjectWidget {
  const EmoticonsPageArea({super.key, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderPageArea();
}

class _RenderPageArea extends RenderProxyBox {}

/// Lets slivers that measure their child, such as the paged lists' first-page
/// SliverFillRemaining(hasScrollBody: false), hold Emoticons.
///
/// A LayoutBuilder cannot report intrinsic sizes, so measuring it threw on
/// every frame and the error or empty state never appeared. Reporting zero
/// makes those slivers fill the space left, where the content centers itself.
class _NoIntrinsicSize extends SingleChildRenderObjectWidget {
  const _NoIntrinsicSize({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderNoIntrinsicSize();
}

class _RenderNoIntrinsicSize extends RenderProxyBox {
  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) => 0;

  @override
  double computeMinIntrinsicHeight(double width) => 0;

  @override
  double computeMaxIntrinsicHeight(double width) => 0;
}
