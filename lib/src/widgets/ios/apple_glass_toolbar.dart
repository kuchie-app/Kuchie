// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:flutter/foundation.dart'
    show Factory, defaultTargetPlatform, kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../utils/extensions/custom_extensions.dart';
import '../../utils/motion/reduce_motion.dart';
import 'apple_glass_capability.dart';
import 'route_glass_view.dart';

const _viewType = 'kuchie/apple_liquid_glass/toolbar';

class AppleGlassToolbarMenuItem {
  const AppleGlassToolbarMenuItem({
    required this.id,
    required this.title,
    required this.symbol,
    required this.fallbackIcon,
    this.onSelected,
    this.selected = false,
    this.destructive = false,
    this.children = const [],
    this.subtitle,
    this.inline = false,
  }) : assert(onSelected == null || children.length == 0);

  final String id;
  final String title;
  final String symbol;
  final IconData fallbackIcon;
  final VoidCallback? onSelected;
  final bool selected;
  final bool destructive;
  final List<AppleGlassToolbarMenuItem> children;

  /// A second, smaller line under the title.
  final String? subtitle;

  /// Shows [children] in place as a section, not as a submenu.
  final bool inline;

  bool get enabled => onSelected != null || children.isNotEmpty;

  Map<String, Object> toNative() => {
    'id': id,
    'title': title,
    'symbol': symbol,
    'enabled': enabled,
    'selected': selected,
    'destructive': destructive,
    'children': [for (final item in children) item.toNative()],
    'subtitle': ?subtitle,
    if (inline) 'inline': true,
  };

  bool _matches(AppleGlassToolbarMenuItem other) =>
      id == other.id &&
      title == other.title &&
      symbol == other.symbol &&
      enabled == other.enabled &&
      selected == other.selected &&
      destructive == other.destructive &&
      subtitle == other.subtitle &&
      inline == other.inline &&
      _sameMenu(children, other.children);

  static bool _sameMenu(
    List<AppleGlassToolbarMenuItem> first,
    List<AppleGlassToolbarMenuItem> second,
  ) =>
      identical(first, second) ||
      (first.length == second.length &&
          first.asMap().entries.every(
            (entry) => entry.value._matches(second[entry.key]),
          ));

  VoidCallback? _callback(String selectedID) {
    if (id == selectedID) return onSelected;
    for (final item in children) {
      final callback = item._callback(selectedID);
      if (callback != null) return callback;
    }
    return null;
  }

  static List<PopupMenuEntry<AppleGlassToolbarMenuItem>> _fallbackEntries(
    BuildContext context,
    List<AppleGlassToolbarMenuItem> items,
  ) => [
    for (final item in items)
      PopupMenuItem<AppleGlassToolbarMenuItem>(
        value: item,
        enabled: item.enabled,
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          textColor: item.destructive ? context.colorScheme.error : null,
          iconColor: item.destructive ? context.colorScheme.error : null,
          leading: Icon(item.selected ? Icons.check : item.fallbackIcon),
          title: Text(item.title),
          trailing: item.children.isEmpty
              ? null
              : const Icon(Icons.chevron_right),
        ),
      ),
  ];
}

class AppleGlassToolbarAction {
  const AppleGlassToolbarAction({
    required this.id,
    required this.symbol,
    required this.label,
    required this.onPressed,
    this.fallbackIcon,
    this.fallback,
    this.color,
    this.title,
    this.alignTitleLeading = false,
    this.accessibilityValue,
    this.width = 48,
    this.menu = const [],
  }) : assert(fallbackIcon != null || fallback != null),
       assert(onPressed == null || menu.length == 0),
       assert(width >= 48);

  final String id;
  final String symbol;
  final String label;
  final VoidCallback? onPressed;
  final IconData? fallbackIcon;
  final Widget? fallback;
  final Color? color;
  final String? title;
  final bool alignTitleLeading;
  final String? accessibilityValue;
  final double width;
  final List<AppleGlassToolbarMenuItem> menu;

  bool get _enabled => onPressed != null || menu.any((item) => item.enabled);

  ({
    String id,
    String symbol,
    String label,
    bool enabled,
    int? color,
    String? title,
    bool alignTitleLeading,
    String? accessibilityValue,
    double width,
  })
  get _native => (
    id: id,
    symbol: symbol,
    label: label,
    enabled: _enabled,
    color: color?.toARGB32(),
    title: title,
    alignTitleLeading: alignTitleLeading,
    accessibilityValue: accessibilityValue,
    width: width,
  );

  bool _matches(AppleGlassToolbarAction other) =>
      _native == other._native &&
      AppleGlassToolbarMenuItem._sameMenu(menu, other.menu);

  Widget _fallbackButton() =>
      fallback ??
      (menu.isNotEmpty
          ? _AppleGlassToolbarFallbackMenu(this)
          : IconButton(
              icon: Icon(fallbackIcon),
              tooltip: label,
              color: color,
              onPressed: onPressed,
            ));
}

class _AppleGlassToolbarFallbackMenu extends StatelessWidget {
  const _AppleGlassToolbarFallbackMenu(this.action);

  final AppleGlassToolbarAction action;

  @override
  Widget build(BuildContext context) {
    Future<void> select(AppleGlassToolbarMenuItem item) async {
      if (item.children.isEmpty) {
        item.onSelected?.call();
        return;
      }
      final anchor = context.findRenderObject()! as RenderBox;
      final overlay =
          Navigator.of(context).overlay!.context.findRenderObject()!
              as RenderBox;
      final offset = anchor.localToGlobal(Offset.zero, ancestor: overlay);
      final position = RelativeRect.fromSize(
        offset & anchor.size,
        overlay.size,
      );
      while (item.children.isNotEmpty) {
        if (!context.mounted) return;
        final next = await showMenu<AppleGlassToolbarMenuItem>(
          context: context,
          position: position,
          items: AppleGlassToolbarMenuItem._fallbackEntries(
            context,
            item.children,
          ),
          popUpAnimationStyle: context.motionStyle,
        );
        if (next == null) return;
        item = next;
      }
      if (context.mounted) item.onSelected?.call();
    }

    return PopupMenuButton<AppleGlassToolbarMenuItem>(
      icon: Icon(action.fallbackIcon, color: action.color),
      tooltip: action.label,
      enabled: action._enabled,
      onSelected: select,
      itemBuilder: (context) =>
          AppleGlassToolbarMenuItem._fallbackEntries(context, action.menu),
      popUpAnimationStyle: context.motionStyle,
    );
  }
}

class AppleGlassToolbarButton extends StatelessWidget {
  const AppleGlassToolbarButton({
    super.key,
    required this.id,
    required this.symbol,
    required this.label,
    required this.onPressed,
    this.fallbackIcon,
    this.fallback,
    this.color,
    this.title,
    this.alignTitleLeading = false,
    this.accessibilityValue,
    this.width = 48,
    this.dark,
    this.shade,
    this.menu = const [],
    this.allowParentScroll = false,
    this.wide = false,
  }) : assert(fallbackIcon != null || fallback != null);

  final String id;
  final String symbol;
  final String label;
  final VoidCallback? onPressed;
  final IconData? fallbackIcon;
  final Widget? fallback;
  final Color? color;
  final String? title;
  final bool alignTitleLeading;
  final String? accessibilityValue;
  final double width;
  final bool? dark;

  /// Keeps the glass this colour whatever lies behind it.
  final Color? shade;
  final List<AppleGlassToolbarMenuItem> menu;
  final bool allowParentScroll;

  /// See [AppleGlassToolbar.wide].
  final bool wide;

  @override
  Widget build(BuildContext context) => AppleGlassToolbar(
    dark: dark,
    shade: shade,
    allowParentScroll: allowParentScroll,
    wide: wide,
    actions: [
      AppleGlassToolbarAction(
        id: id,
        symbol: symbol,
        label: label,
        onPressed: onPressed,
        fallbackIcon: fallbackIcon,
        fallback: fallback,
        color: color,
        title: title,
        alignTitleLeading: alignTitleLeading,
        accessibilityValue: accessibilityValue,
        width: width,
        menu: menu,
      ),
    ],
  );
}

/// Space between a bar's glass buttons and the screen edge.
///
/// Glass buttons draw 2pt inside their 48pt box, so 14 lines their visible
/// edge up with the 16pt title and content margin on both sides.
const kAppleGlassBarInset = 14.0;

/// Space between a bar's search field and the glass button beside it.
///
/// With the 2pt the button draws inside its box this leaves the 8pt gap
/// between the visible shapes, the standard set by the owner's screenshot.
/// Use it wherever a search field sits beside a glass button.
const kAppleGlassFieldGap = 5.0;

/// Space between two separate glass buttons in a search bar: with the 2pt
/// each draws inside its box this leaves the standard 8pt gap.
const kAppleGlassButtonGap = 3.0;

/// Side margin of a bar that holds a search field. Its glass buttons draw
/// 2pt inside their box, so the trailing one lines up 16pt from the edge;
/// the field pads itself by those 2pt to line up 16pt from the other edge.
const kAppleGlassSearchBarSpacing = kAppleGlassBarInset;

/// Leading slot that holds one glass button at [kAppleGlassBarInset].
const kAppleGlassLeadingWidth = kAppleGlassBarInset + 48;

/// Applies the glass bar margins to every AppBar below [context].
ThemeData appleGlassBarTheme(ThemeData theme) => theme.copyWith(
  appBarTheme: theme.appBarTheme.copyWith(
    actionsPadding: const EdgeInsetsDirectional.only(end: kAppleGlassBarInset),
    leadingWidth: kAppleGlassLeadingWidth,
  ),
);

class AppleGlassToolbar extends StatelessWidget {
  const AppleGlassToolbar({
    super.key,
    required this.actions,
    this.fallback,
    this.dark,
    this.shade,
    this.joined = false,
    this.allowParentScroll = false,
    this.wide = false,
  });

  final List<AppleGlassToolbarAction> actions;
  final Widget? fallback;
  final bool? dark;
  final Color? shade;
  final bool joined;
  final bool allowParentScroll;

  /// Uses native glass on any width while glass is on, not only on a phone:
  /// for an iPad bar that draws its own room for a 48pt button.
  /// Shaded glass, which floats over a page in the reader, always does.
  final bool wide;

  Widget _fallback() =>
      fallback ??
      (actions.length == 1
          ? actions.single._fallbackButton()
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final action in actions) action._fallbackButton(),
              ],
            ));

  @override
  Widget build(BuildContext context) {
    if (actions.isEmpty) return const SizedBox.shrink();
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.iOS ||
        !(supportsAppleGlass(context) ||
            ((wide || shade != null) && appleGlassEnabled(context)))) {
      return _fallback();
    }
    return Center(
      widthFactor: 1,
      heightFactor: 1,
      child: _NativeGlassToolbar(
        actions: actions,
        dark: dark ?? (Theme.of(context).brightness == Brightness.dark),
        shade: shade,
        joined: joined,
        allowParentScroll: allowParentScroll,
        direction: Directionality.of(context),
      ),
    );
  }
}

class _NativeGlassToolbar extends StatefulWidget {
  const _NativeGlassToolbar({
    required this.actions,
    required this.dark,
    required this.shade,
    required this.joined,
    required this.allowParentScroll,
    required this.direction,
  });

  final List<AppleGlassToolbarAction> actions;
  final bool dark;
  final Color? shade;
  final bool joined;
  final bool allowParentScroll;
  final TextDirection direction;

  Map<String, Object?> get configuration => {
    'dark': dark,
    if (shade != null) 'shade': shade!.toARGB32(),
    'joined': joined,
    'rtl': direction == TextDirection.rtl,
    'actions': [
      for (final action in actions)
        {
          'id': action.id,
          'symbol': action.symbol,
          'label': action.label,
          'enabled': action._enabled,
          'width': action.width,
          if (action.menu.isNotEmpty)
            'menu': [for (final item in action.menu) item.toNative()],
          if (action.title != null) 'title': action.title,
          if (action.alignTitleLeading) 'alignTitleLeading': true,
          if (action.accessibilityValue != null)
            'accessibilityValue': action.accessibilityValue,
          if (action.color != null) 'color': action.color!.toARGB32(),
        },
    ],
  };

  @override
  State<_NativeGlassToolbar> createState() => _NativeGlassToolbarState();
}

class _NativeGlassToolbarState extends State<_NativeGlassToolbar> {
  MethodChannel? _channel;

  void _created(int viewId) {
    if (!mounted) return;
    _channel = MethodChannel('$_viewType/$viewId')
      ..setMethodCallHandler((call) async {
        if (!mounted) return;
        if (call.method == 'menuSelect') {
          final selection = call.arguments;
          if (selection is! Map || selection['item'] is! String) return;
          for (final action in widget.actions) {
            if (action.id != selection['action']) continue;
            for (final item in action.menu) {
              final callback = item._callback(selection['item'] as String);
              if (callback == null) continue;
              callback();
              return;
            }
          }
          return;
        }
        if (call.method != 'press') throw MissingPluginException();
        for (final action in widget.actions) {
          if (action.id == call.arguments) {
            action.onPressed?.call();
            return;
          }
        }
      });
    _update();
  }

  void _update() =>
      unawaited(_channel?.invokeMethod<void>('update', widget.configuration));

  @override
  void didUpdateWidget(_NativeGlassToolbar previous) {
    super.didUpdateWidget(previous);
    if (previous.dark != widget.dark ||
        previous.shade != widget.shade ||
        previous.joined != widget.joined ||
        previous.direction != widget.direction ||
        previous.actions.length != widget.actions.length ||
        widget.actions.asMap().entries.any(
          (entry) => !entry.value._matches(previous.actions[entry.key]),
        )) {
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
    width: widget.actions.fold<double>(
      0,
      (width, action) => width + action.width,
    ),
    height: 48,
    child: RouteGlassView(
      child: UiKitView(
        viewType: _viewType,
        layoutDirection: widget.direction,
        creationParams: widget.configuration,
        creationParamsCodec: const StandardMessageCodec(),
        onPlatformViewCreated: _created,
        gestureRecognizers: widget.allowParentScroll
            ? const {}
            : {
                Factory<OneSequenceGestureRecognizer>(
                  EagerGestureRecognizer.new,
                ),
              },
      ),
    ),
  );
}
