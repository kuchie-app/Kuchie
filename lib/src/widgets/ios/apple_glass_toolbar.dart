// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show Factory, defaultTargetPlatform, kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../utils/extensions/custom_extensions.dart';
import '../../utils/motion/motion_tier.dart';
import '../../utils/motion/pop_on_change.dart';
import '../../utils/motion/reduce_motion.dart';
import 'apple_glass_capability.dart';
import 'apple_glass_popover.dart';
import 'apple_glass_popup_button.dart';
import 'route_glass_view.dart';
import 'side_bar.dart';
import 'side_fold.dart';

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

  /// The same item in a menu where its id may be taken.
  AppleGlassToolbarMenuItem _under(String prefix) => AppleGlassToolbarMenuItem(
    id: '$prefix-$id',
    title: title,
    symbol: symbol,
    fallbackIcon: fallbackIcon,
    onSelected: onSelected,
    selected: selected,
    destructive: destructive,
    children: [for (final item in children) item._under(prefix)],
    subtitle: subtitle,
    inline: inline,
  );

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
    this.symbolLeading = false,
    this.alignTitleLeading = false,
    this.accessibilityValue,
    this.width = 48,
    this.menu = const [],
    this.popup,
    this.pops = false,
    this.hold,
  }) : assert(fallbackIcon != null || fallback != null),
       assert(onPressed == null || menu.length == 0),
       assert(popup == null || (onPressed == null && menu.length == 0)),
       assert(width >= 48);

  final String id;

  /// Empty for a button of [title] alone.
  final String symbol;
  final String label;
  final VoidCallback? onPressed;
  final IconData? fallbackIcon;
  final Widget? fallback;
  final Color? color;
  final String? title;

  /// Draws the symbol at its full size before [title], not small after it.
  final bool symbolLeading;
  final bool alignTitleLeading;
  final String? accessibilityValue;
  final double width;
  final List<AppleGlassToolbarMenuItem> menu;

  /// Opens these beside the button, for entries [menu] can't show.
  final PopupMenuItemBuilder<void>? popup;

  /// Springs from one [symbol] to the next, for a button that turns
  /// something on and off.
  final bool pops;

  /// What holding the button down does, and its name for VoiceOver, which
  /// offers it as an action of its own.
  final ({String label, VoidCallback onHold})? hold;

  bool get _enabled =>
      onPressed != null || popup != null || menu.any((item) => item.enabled);

  ({
    String id,
    String symbol,
    String label,
    bool enabled,
    int? color,
    String? title,
    bool symbolLeading,
    bool alignTitleLeading,
    String? accessibilityValue,
    double width,
    String? hold,
  })
  get _native => (
    id: id,
    symbol: symbol,
    label: label,
    enabled: _enabled,
    color: color?.toARGB32(),
    title: title,
    symbolLeading: symbolLeading,
    alignTitleLeading: alignTitleLeading,
    accessibilityValue: accessibilityValue,
    width: width,
    hold: hold?.label,
  );

  bool _matches(AppleGlassToolbarAction other) =>
      _native == other._native &&
      AppleGlassToolbarMenuItem._sameMenu(menu, other.menu);

  /// This button in another one's menu, which has room for its label.
  AppleGlassToolbarMenuItem asMenuItem() => AppleGlassToolbarMenuItem(
    id: 'button-$id',
    title: title ?? label,
    symbol: symbol,
    fallbackIcon: fallbackIcon ?? Icons.more_horiz,
    onSelected: menu.isEmpty ? onPressed : null,
    selected: color != null,
    children: [for (final item in menu) item._under(id)],
  );

  /// What stands for it where there is no native glass.
  Widget fallbackButton(BuildContext context) =>
      fallback ??
      switch (popup) {
        final popup? => AppleGlassPopupButton<void>(
          tooltip: label,
          icon: Icon(fallbackIcon, color: color),
          itemBuilder: popup,
          popUpAnimationStyle: context.motionStyle,
        ),
        null when menu.isNotEmpty => _AppleGlassToolbarFallbackMenu(this),
        null => _iconButton(),
      };

  Widget _iconButton() {
    final hold = this.hold;
    final button = IconButton(
      icon: pops
          ? PopOnChange(value: fallbackIcon, child: Icon(fallbackIcon))
          : Icon(fallbackIcon),
      tooltip: hold == null ? label : null,
      color: color,
      onPressed: onPressed,
      onLongPress: hold?.onHold,
    );
    if (hold == null) return button;
    // A tooltip would open with the same hold.
    return Semantics(
      onLongPressHint: hold.label,
      child: Tooltip(
        message: label,
        triggerMode: TooltipTriggerMode.manual,
        child: button,
      ),
    );
  }
}

/// An action that says what it does, beside [symbol] or, without one, in
/// words alone. As wide as its words.
AppleGlassToolbarAction wordedGlassAction(
  BuildContext context, {
  required String id,
  required String title,
  required String label,
  required VoidCallback? onPressed,
  String symbol = '',
  IconData? icon,
  Color? color,
}) {
  assert(symbol.isEmpty == (icon == null));
  final painter = TextPainter(
    text: TextSpan(
      text: title,
      // As the native button writes: in the system's font, whatever the app's.
      style: const TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w600,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    ),
    maxLines: 1,
    textDirection: Directionality.of(context),
  )..layout();
  final words = painter.width;
  painter.dispose();
  final style = TextButton.styleFrom(foregroundColor: color);
  return AppleGlassToolbarAction(
    id: id,
    symbol: symbol,
    label: label,
    title: title,
    symbolLeading: symbol.isNotEmpty,
    width: math.max(48, words.ceil() + (symbol.isEmpty ? 34.0 : 66.0)),
    color: onPressed == null ? null : color,
    onPressed: onPressed,
    fallback: Tooltip(
      message: label,
      child: icon == null
          ? TextButton(style: style, onPressed: onPressed, child: Text(title))
          : TextButton.icon(
              style: style,
              onPressed: onPressed,
              icon: Icon(icon),
              label: Text(title),
            ),
    ),
  );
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
    this.pops = false,
    this.hold,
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

  /// See [AppleGlassToolbarAction.pops].
  final bool pops;

  /// See [AppleGlassToolbarAction.hold].
  final ({String label, VoidCallback onHold})? hold;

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
        pops: pops,
        hold: hold,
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
    this.maxWidth,
    this.quiet = false,
    this.gap = 0,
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

  /// Buttons get narrower where together they are wider than this.
  final double? maxWidth;

  /// Smaller, thinner and softer symbols, with a line after the first button:
  /// for a bar of many that lies over a list.
  final bool quiet;

  /// Extra room for each button, half of it for the first, which starts at
  /// the edge.
  final double gap;

  Widget _fallback(BuildContext context) =>
      fallback ??
      (actions.length == 1
          ? actions.single.fallbackButton(context)
          : Flex(
              direction: SideBarAxis.uprightOf(context)
                  ? Axis.vertical
                  : Axis.horizontal,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final action in actions) action.fallbackButton(context),
              ],
            ));

  @override
  Widget build(BuildContext context) {
    if (actions.isEmpty) return const SizedBox.shrink();
    final upright = SideBarAxis.uprightOf(context);
    if (upright && FoldingToolbar.asks(context)) {
      return FoldingToolbar(toolbar: this);
    }
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.iOS ||
        SideBarAxis.onGlassOf(context) ||
        !(supportsAppleGlass(context) ||
            ((wide || upright || shade != null) &&
                appleGlassEnabled(context)))) {
      return _fallback(context);
    }
    return Center(
      widthFactor: 1,
      heightFactor: 1,
      child: _NativeGlassToolbar(
        actions: actions,
        dark: dark ?? (Theme.of(context).brightness == Brightness.dark),
        shade: shade,
        joined: joined,
        quiet: quiet,
        gap: gap,
        // The strip scrolls when it holds more than fits.
        allowParentScroll: allowParentScroll || upright,
        maxWidth: maxWidth,
        direction: Directionality.of(context),
        upright: upright,
        moves: context.motionTier != MotionTier.off,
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
    required this.quiet,
    required this.gap,
    required this.allowParentScroll,
    required this.maxWidth,
    required this.direction,
    required this.upright,
    required this.moves,
  });

  /// False without animations.
  final bool moves;
  final List<AppleGlassToolbarAction> actions;
  final bool dark;
  final Color? shade;
  final bool joined;
  final bool quiet;
  final double gap;
  final bool allowParentScroll;
  final double? maxWidth;
  final TextDirection direction;

  /// One below the other, each a round button.
  final bool upright;

  /// How wide each action is drawn, in order.
  List<double> get widths {
    if (upright) return List.filled(actions.length, 48);
    final wanted = [
      for (final (index, action) in actions.indexed)
        action.width + (index == 0 ? gap / 2 : gap),
    ];
    final whole = wanted.fold<double>(0, (sum, width) => sum + width);
    final fits = math.min(1, (maxWidth ?? whole) / whole);
    return [for (final width in wanted) width * fits];
  }

  Map<String, Object?> get configuration => {
    'dark': dark,
    if (shade != null) 'shade': shade!.toARGB32(),
    'joined': joined,
    if (quiet) 'quiet': true,
    'rtl': direction == TextDirection.rtl,
    if (upright) 'upright': true,
    'actions': [
      for (final (index, action) in actions.indexed)
        {
          'id': action.id,
          'symbol': action.symbol,
          'label': action.label,
          'enabled': action._enabled,
          'width': widths[index],
          if (action.menu.isNotEmpty)
            'menu': [for (final item in action.menu) item.toNative()],
          if (action.title != null && !upright) 'title': action.title,
          if (action.pops && moves) 'pops': true,
          if (action.hold case final hold?) 'hold': hold.label,
          if (action.symbolLeading) 'symbolLeading': true,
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

  /// What the native view is made with. Put together once: a menu of a
  /// thousand chapters takes its time.
  late final Map<String, Object?> _first = widget.configuration;

  /// The buttons changed before there was a native view to tell.
  bool _changedEarly = false;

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
        if (call.method == 'hold') {
          for (final action in widget.actions) {
            if (action.id == call.arguments) action.hold?.onHold();
          }
          return;
        }
        if (call.method != 'press') throw MissingPluginException();
        for (final (index, action) in widget.actions.indexed) {
          if (action.id == call.arguments) {
            action.onPressed?.call();
            if (action.popup case final popup?) _openPopup(index, popup);
            return;
          }
        }
      });
    if (_changedEarly) _update();
  }

  void _openPopup(int index, PopupMenuItemBuilder<void> popup) {
    final bar = context.findRenderObject()! as RenderBox;
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final widths = widget.widths;
    final before = widths.take(index).fold<double>(0, (sum, w) => sum + w);
    final button = widget.upright
        ? Rect.fromLTWH(0, before, bar.size.width, widths[index])
        : Rect.fromLTWH(
            widget.direction == TextDirection.rtl
                ? bar.size.width - before - widths[index]
                : before,
            0,
            widths[index],
            bar.size.height,
          );
    unawaited(
      showAppleGlassMenu<void>(
        context: context,
        position: RelativeRect.fromRect(
          button.shift(bar.localToGlobal(Offset.zero, ancestor: overlay)),
          Offset.zero & overlay.size,
        ),
        items: popup(context),
        popUpAnimationStyle: context.motionStyle,
      ),
    );
  }

  void _update() =>
      unawaited(_channel?.invokeMethod<void>('update', widget.configuration));

  @override
  void didUpdateWidget(_NativeGlassToolbar previous) {
    super.didUpdateWidget(previous);
    if (previous.dark != widget.dark ||
        previous.shade != widget.shade ||
        previous.joined != widget.joined ||
        previous.quiet != widget.quiet ||
        previous.gap != widget.gap ||
        previous.maxWidth != widget.maxWidth ||
        previous.direction != widget.direction ||
        previous.upright != widget.upright ||
        previous.moves != widget.moves ||
        previous.actions.length != widget.actions.length ||
        widget.actions.asMap().entries.any(
          (entry) => !entry.value._matches(previous.actions[entry.key]),
        )) {
      if (_channel == null) {
        _changedEarly = true;
      } else {
        _update();
      }
    }
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final length = widget.widths.fold<double>(0, (sum, width) => sum + width);
    return SizedBox(
      width: widget.upright ? 48 : length,
      height: widget.upright ? length : 48,
      child: RouteGlassView(
        child: UiKitView(
          viewType: _viewType,
          layoutDirection: widget.direction,
          creationParams: _first,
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
}
