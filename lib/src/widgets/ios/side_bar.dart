// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'apple_glass_capability.dart';
import 'apple_glass_surface.dart';
import 'apple_glass_toolbar.dart';
import 'route_glass_view.dart';
import 'side_fold.dart';

/// The strip an iPhone Duo keeps beside the page, in line with its camera and
/// status bar. Its buttons and tabs stand there, one below the other, as
/// Apple asks (Designing for iPhone Duo, Vertical controls).
///
/// Only a Duo has one: closed, and open on its side. Any other iPhone keeps
/// room at both sides or at none.
@immutable
class SideBar {
  const SideBar({
    required this.left,
    required this.width,
    required this.top,
    required this.bottom,
  });

  /// Which side of the screen; the same in a right-to-left language.
  final bool left;
  final double width;

  /// The room the camera and the status bar take of its height, and what the
  /// round corners do.
  final double top;
  final double bottom;

  static SideBar? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SideBarScope>()?.bar;

  /// Narrower than this is a rounded corner, not a strip for buttons.
  static const _minWidth = 60.0;

  /// The strip of a screen of [size] that keeps [padding] free, or null.
  static SideBar? measure(Size size, EdgeInsets padding) {
    final left = padding.left >= _minWidth;
    if (left == (padding.right >= _minWidth)) return null;
    if (left ? padding.right > 0 : padding.left > 0) return null;
    // Measured in Apple's simulator; iOS's own answer replaces them.
    final (top, bottom) = switch (size) {
      // Closed on its side: the camera alone, above or below.
      _ when size.height < 500 => left ? (90.0, 34.0) : (34.0, 90.0),
      // Open: the status bar, the inner camera is hidden.
      _ when size.width >= size.height => (106.0, 34.0),
      // Closed: the camera and the status bar below it.
      _ => (162.0, 34.0),
    };
    return SideBar(
      left: left,
      width: left ? padding.left : padding.right,
      top: top,
      bottom: bottom,
    );
  }

  SideBar withRoom({required double top, required double bottom}) =>
      SideBar(left: left, width: width, top: top, bottom: bottom);

  @override
  bool operator ==(Object other) =>
      other is SideBar &&
      other.left == left &&
      other.width == width &&
      other.top == top &&
      other.bottom == bottom;

  @override
  int get hashCode => Object.hash(left, width, top, bottom);
}

class _SideBarScope extends InheritedWidget {
  const _SideBarScope({required this.bar, required super.child});

  final SideBar? bar;

  @override
  bool updateShouldNotify(_SideBarScope oldWidget) => oldWidget.bar != bar;
}

/// Finds the strip for the whole app. It belongs around the navigator.
class SideBarHost extends StatefulWidget {
  const SideBarHost({super.key, required this.child});

  final Widget child;

  @override
  State<SideBarHost> createState() => _SideBarHostState();
}

typedef _Pose = (double width, double height, bool left);

class _SideBarHostState extends State<SideBarHost> {
  static const _channel = MethodChannel('kuchie/side_bar');

  /// iOS's own answer for each way the phone was held so far. The next time
  /// it is there from the first frame.
  final _rooms = <_Pose, ({double top, double bottom})>{};

  bool get _iOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    if (!_iOS) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'room') _onRoom(call.arguments);
    });
    unawaited(_ask());
  }

  Future<void> _ask() async {
    try {
      _onRoom(await _channel.invokeMethod<Object?>('room'));
    } on MissingPluginException {
      // The measured room stands in.
    } on PlatformException {
      // The same.
    }
  }

  void _onRoom(Object? answer) {
    if (!mounted || answer is! Map) return;
    final values = [
      for (final key in ['width', 'height', 'top', 'bottom'])
        (answer[key] as num?)?.toDouble(),
    ];
    if (values.contains(null)) return;
    final [width!, height!, top!, bottom!] = values;
    // Nonsense would push every button off the screen.
    if (top < 0 || bottom < 0 || top + bottom > height * .6) return;
    final pose = (width, height, answer['left'] == true);
    final room = (top: top, bottom: bottom);
    if (_rooms[pose] == room) return;
    setState(() => _rooms[pose] = room);
  }

  @override
  void dispose() {
    if (_iOS) _channel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    var bar = _iOS
        ? SideBar.measure(
            MediaQuery.sizeOf(context),
            MediaQuery.viewPaddingOf(context),
          )
        : null;
    if (bar != null) {
      final size = MediaQuery.sizeOf(context);
      final room =
          _rooms[(
            size.width.roundToDouble(),
            size.height.roundToDouble(),
            bar.left,
          )];
      if (room != null) {
        bar = bar.withRoom(top: room.top, bottom: room.bottom);
      }
    }
    return _SideBarScope(bar: bar, child: widget.child);
  }
}

/// Everything inside is in the strip: groups of buttons stand upright.
class SideBarAxis extends InheritedWidget {
  const SideBarAxis({super.key, this.onGlass = false, required super.child});

  /// The buttons share one piece of glass, so they bring none of their own.
  final bool onGlass;

  static bool uprightOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SideBarAxis>() != null;

  static bool onGlassOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SideBarAxis>()?.onGlass ??
      false;

  @override
  bool updateShouldNotify(SideBarAxis oldWidget) =>
      oldWidget.onGlass != onGlass;
}

/// The strip's contents: [top] below the camera, [bottom] at its end, the
/// app's tabs or a page's own buttons. What doesn't fit goes in the "…" menu;
/// what can't, scrolls.
class SideBarColumn extends StatelessWidget {
  const SideBarColumn({
    super.key,
    required this.bar,
    this.top = const [],
    this.bottom,
  });

  final SideBar bar;
  final List<Widget> top;
  final Widget? bottom;

  /// Between two groups of buttons, whose glass draws 2pt inside their box.
  static const gap = 4.0;

  /// Two buttons at the top stay in reach however much is at the end.
  static const _topRoom = 100.0;

  @override
  Widget build(BuildContext context) => SideBarAxis(
    child: Padding(
      padding: EdgeInsets.only(top: bar.top, bottom: bar.bottom),
      child: LayoutBuilder(
        builder: (context, box) => SideFold(
          room: switch (bottom) {
            final PreferredSizeWidget tabs =>
              box.maxHeight - tabs.preferredSize.height,
            _ => box.maxHeight,
          },
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  // The page's scroll controller is for its own list alone.
                  primary: false,
                  // The page behind the free part still gets its taps.
                  hitTestBehavior: HitTestBehavior.deferToChild,
                  child: Column(
                    children: [
                      for (final (index, control) in top.indexed)
                        SideFoldSlot(
                          index: index,
                          child: _GapBelow(child: control),
                        ),
                    ],
                  ),
                ),
              ),
              if (bottom != null)
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: math.max(0, box.maxHeight - _topRoom),
                  ),
                  child: SingleChildScrollView(
                    primary: false,
                    hitTestBehavior: HitTestBehavior.deferToChild,
                    child: SideFoldSlot(index: top.length, child: bottom!),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// [SideBarColumn.gap] below a button, none below one that is not there now.
class _GapBelow extends SingleChildRenderObjectWidget {
  const _GapBelow({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderGapBelow();
}

class _RenderGapBelow extends RenderProxyBox {
  @override
  void performLayout() {
    child!.layout(constraints, parentUsesSize: true);
    final box = child!.size;
    size = constraints.constrain(
      box.isEmpty ? Size.zero : Size(box.width, box.height + SideBarColumn.gap),
    );
  }
}

/// Plain icon buttons in the strip, on one capsule of glass while glass is on.
class SideCapsule extends StatelessWidget {
  const SideCapsule({super.key, required this.children});

  final List<Widget> children;

  static const _extent = 44.0;

  @override
  Widget build(BuildContext context) {
    final glass = appleGlassEnabled(context);
    final icons = SideBarAxis(
      onGlass: true,
      child: IconButtonTheme(
        data: IconButtonThemeData(
          style: IconButton.styleFrom(
            fixedSize: const Size.square(_extent),
            minimumSize: const Size.square(_extent),
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            // As the symbols of the tabs below them.
            iconSize: 24,
            foregroundColor: Theme.of(context).colorScheme.onSurface,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final child in children)
              ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: _extent,
                  maxHeight: _extent,
                ),
                child: child,
              ),
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.all(2),
      child: glass
          ? RouteGlassView(
              child: AppleGlassSurface(capsule: true, child: icons),
            )
          : icons,
    );
  }
}

/// A page beside the strip. The bars on it hand their buttons over with
/// [SideControls]. Without a strip it is [child] and nothing else.
class SideFrame extends StatefulWidget {
  const SideFrame({
    super.key,
    this.tabs,
    this.edgeToEdge = false,
    this.stripBuilder,
    required this.child,
  });

  /// The app's tabs, at the end of the strip.
  final Widget? tabs;

  /// The page runs on behind the strip and keeps its own content clear of it.
  final bool edgeToEdge;

  /// Around the strip's buttons, for bars that come and go.
  final Widget Function(Widget strip)? stripBuilder;
  final Widget child;

  @override
  State<SideFrame> createState() => _SideFrameState();
}

class _Handed {
  _Handed({required this.atEnd});

  final bool atEnd;
  List<Widget> controls = const [];
}

class _SideFrameState extends State<SideFrame> {
  /// The page stays what it was when the strip comes and goes.
  final _childKey = GlobalKey();

  /// In the order the pages came; the last one is on top.
  final _handed = ValueNotifier<List<_Handed>>(const []);

  void _put(_Handed handed) {
    final list = _handed.value;
    _handed.value = list.contains(handed) ? [...list] : [...list, handed];
  }

  void _take(_Handed handed) {
    if (!_handed.value.contains(handed)) return;
    _handed.value = [
      for (final other in _handed.value)
        if (other != handed) other,
    ];
  }

  @override
  void dispose() {
    _handed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final child = KeyedSubtree(key: _childKey, child: widget.child);
    final bar = SideBar.maybeOf(context);
    final padding = MediaQuery.paddingOf(context);
    // A page inside one that has the strip shares it.
    if (bar == null || (bar.left ? padding.left : padding.right) < bar.width) {
      final outer = context
          .dependOnInheritedWidgetOfExactType<_SideFrameScope>()
          ?.frame;
      return _SideFrameScope(frame: outer, child: child);
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          left: bar.left && !widget.edgeToEdge ? bar.width : 0,
          right: bar.left || widget.edgeToEdge ? 0 : bar.width,
          child: MediaQuery.removePadding(
            context: context,
            removeLeft: bar.left && !widget.edgeToEdge,
            removeRight: !bar.left && !widget.edgeToEdge,
            child: _SideFrameScope(frame: this, child: child),
          ),
        ),
        Positioned(
          left: bar.left ? 0 : null,
          right: bar.left ? null : 0,
          top: 0,
          bottom: 0,
          width: bar.width,
          child: ValueListenableBuilder(
            valueListenable: _handed,
            builder: (context, handed, _) {
              List<Widget> last({required bool atEnd}) =>
                  handed
                      .where((handed) => handed.atEnd == atEnd)
                      .lastOrNull
                      ?.controls ??
                  const [];
              final end = last(atEnd: true);
              final strip = SideBarColumn(
                bar: bar,
                top: last(atEnd: false),
                bottom:
                    widget.tabs ??
                    (end.isEmpty
                        ? null
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            children: end,
                          )),
              );
              return widget.stripBuilder?.call(strip) ?? strip;
            },
          ),
        ),
      ],
    );
  }
}

class _SideFrameScope extends InheritedWidget {
  const _SideFrameScope({required this.frame, required super.child});

  final _SideFrameState? frame;

  @override
  bool updateShouldNotify(_SideFrameScope oldWidget) =>
      oldWidget.frame != frame;
}

/// Around a button in the strip: the page it came from.
class _SidePage extends InheritedWidget {
  const _SidePage({required this.page, required super.child});

  final BuildContext page;

  @override
  bool updateShouldNotify(_SidePage oldWidget) => oldWidget.page != page;
}

/// Keeps the buttons of the bars inside where they are, for a page whose bar
/// is not the one beside the strip.
class SideControlsStay extends StatelessWidget {
  const SideControlsStay({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      _SideFrameScope(frame: null, child: child);
}

/// A bar's button that is written out and builds its [ButtonStyleButton] itself.
abstract interface class WordedAction {}

/// A bar's buttons. With a strip beside the page they move there and
/// [builder] gets none, only what has to stay in the bar because it is
/// written out. Without one, [builder] gets them all.
class SideControls extends StatefulWidget {
  const SideControls({
    super.key,
    this.leading,
    this.actions = const [],
    this.staysInBar = _worded,
    this.plain = false,
    this.atEnd = false,
    required this.builder,
  });

  final Widget? leading;
  final List<Widget> actions;

  /// Whether an action keeps its place in the bar.
  final bool Function(Widget action) staysInBar;

  /// The actions are icon buttons without glass, which get one capsule.
  final bool plain;

  /// At the end of the strip, where a page without tabs has room.
  final bool atEnd;

  final Widget Function(
    BuildContext context,
    Widget? leading,
    List<Widget> actions,
  )
  builder;

  /// A button of words has no room in the strip.
  static bool _worded(Widget action) =>
      action is ButtonStyleButton || action is WordedAction;

  static bool _ownGlass(Widget action) =>
      action is AppleGlassToolbar || action is AppleGlassToolbarButton;

  /// Whether [action] is an icon alone.
  static bool isIcon(Widget action) =>
      action is IconButton || _ownGlass(action);

  /// Whether the bars at [context] have a strip beside them.
  static bool aside(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SideFrameScope>()?.frame !=
      null;

  /// Where a button finds its page's tabs: the strip is outside the page.
  /// Anywhere else that is [context].
  static BuildContext pageOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SidePage>()?.page ?? context;

  @override
  State<SideControls> createState() => _SideControlsState();
}

class _SideControlsState extends State<SideControls> {
  late final _handed = _Handed(atEnd: widget.atEnd);
  _SideFrameState? _frame;
  _SideFrameState? _nextFrame;
  List<Widget>? _next;
  bool _scheduled = false;

  /// After the frame: the strip is above this in the tree.
  void _hand(_SideFrameState? frame, List<Widget>? controls) {
    _nextFrame = frame;
    _next = controls;
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted) return;
      final frame = _nextFrame;
      if (_frame != frame && (_frame?.mounted ?? false)) _frame!._take(_handed);
      _frame = frame;
      if (frame == null || !frame.mounted) return;
      final next = _next;
      if (next == null) {
        frame._take(_handed);
      } else {
        _handed.controls = next;
        frame._put(_handed);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// Neighbouring buttons share a capsule; a toolbar brings its own glass.
  static List<Widget> _capsules(List<Widget> actions) {
    final groups = <List<Widget>>[];
    for (final action in actions) {
      if (SideControls._ownGlass(action) ||
          groups.isEmpty ||
          SideControls._ownGlass(groups.last.first)) {
        groups.add([action]);
      } else {
        groups.last.add(action);
      }
    }
    return [
      for (final group in groups)
        SideControls._ownGlass(group.first)
            ? group.first
            : SideCapsule(children: group),
    ];
  }

  @override
  void dispose() {
    final frame = _frame;
    if (frame != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (frame.mounted) frame._take(_handed);
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final frame = context
        .dependOnInheritedWidgetOfExactType<_SideFrameScope>()
        ?.frame;
    final route = ModalRoute.of(context);
    // A sheet's own bar stays on the sheet.
    if (frame == null || (route != null && route is! PageRoute)) {
      if (_frame != null) _hand(null, null);
      return widget.builder(context, widget.leading, widget.actions);
    }
    // Another tab's page, or one below another, has no say in the strip.
    final shown = TickerMode.valuesOf(context).enabled;
    final themes = InheritedTheme.capture(from: context, to: frame.context);
    final moved = [
      for (final action in widget.actions)
        if (!widget.staysInBar(action)) action,
    ];
    _hand(
      frame,
      shown
          ? [
              for (final control in [
                ?widget.leading,
                if (widget.plain) ..._capsules(moved) else ...moved,
              ])
                _SidePage(page: context, child: themes.wrap(control)),
            ]
          : null,
    );
    return widget.builder(context, null, [
      for (final action in widget.actions)
        if (widget.staysInBar(action)) action,
    ]);
  }
}

/// [bar], with its buttons in the strip beside the page where there is one.
class SideAppBar extends StatelessWidget implements PreferredSizeWidget {
  const SideAppBar(this.bar, {super.key, this.leading, this.staysInBar});

  final AppBar bar;

  /// The page's back button, when [bar] has none of its own.
  final Widget? leading;
  final bool Function(Widget action)? staysInBar;

  @override
  Size get preferredSize => bar.preferredSize;

  @override
  Widget build(BuildContext context) {
    if (!SideControls.aside(context)) return bar;
    return SideControls(
      leading: leading ?? bar.leading ?? _implied(context),
      actions: bar.actions ?? const [],
      staysInBar: staysInBar ?? SideControls._worded,
      builder: (context, leading, actions) =>
          _with(bar, leading: leading, actions: actions),
    );
  }

  /// The button AppBar would have added by itself. It leaves this page,
  /// whatever navigator the strip is on.
  Widget? _implied(BuildContext context) {
    final route = ModalRoute.of(context);
    if (!bar.automaticallyImplyLeading ||
        !(route?.impliesAppBarDismissal ?? false)) {
      return null;
    }
    void leave() => Navigator.of(context).maybePop();
    return route is PageRoute && route.fullscreenDialog
        ? CloseButton(onPressed: leave)
        : BackButton(onPressed: leave);
  }

  /// [bar] with other buttons.
  static AppBar _with(
    AppBar bar, {
    required Widget? leading,
    required List<Widget> actions,
  }) => AppBar(
    key: bar.key,
    leading: leading,
    automaticallyImplyLeading: false,
    title: bar.title,
    actions: actions.isEmpty ? null : actions,
    automaticallyImplyActions: false,
    flexibleSpace: bar.flexibleSpace,
    bottom: bar.bottom,
    elevation: bar.elevation,
    scrolledUnderElevation: bar.scrolledUnderElevation,
    notificationPredicate: bar.notificationPredicate,
    shadowColor: bar.shadowColor,
    surfaceTintColor: bar.surfaceTintColor,
    shape: bar.shape,
    backgroundColor: bar.backgroundColor,
    foregroundColor: bar.foregroundColor,
    iconTheme: bar.iconTheme,
    actionsIconTheme: bar.actionsIconTheme,
    primary: bar.primary,
    centerTitle: bar.centerTitle,
    excludeHeaderSemantics: bar.excludeHeaderSemantics,
    titleSpacing: bar.titleSpacing,
    toolbarOpacity: bar.toolbarOpacity,
    bottomOpacity: bar.bottomOpacity,
    toolbarHeight: bar.toolbarHeight,
    toolbarTextStyle: bar.toolbarTextStyle,
    titleTextStyle: bar.titleTextStyle,
    systemOverlayStyle: bar.systemOverlayStyle,
    forceMaterialTransparency: bar.forceMaterialTransparency,
    clipBehavior: bar.clipBehavior,
    actionsPadding: bar.actionsPadding,
  );
}
