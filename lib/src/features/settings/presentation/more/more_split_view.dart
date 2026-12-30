import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../constants/app_sizes.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/motion/reduce_motion.dart';
import '../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../../widgets/ios/side_bar.dart';
import '../../../local_collection/presentation/local_ui.dart';
import '../../widgets/settings_group_card/settings_group_card.dart';

/// More as iPadOS Settings draws it on a wide screen (an iPad, or an iPhone
/// on its side): the list on the left, the chosen page on the right, under
/// the tabs. Narrow screens keep the list and push each page over it.
bool moreSplitLayout(BuildContext context) =>
    settingsUseIOSGroups(context) &&
    (context.usesTopTabBar || context.isLandscapePhone) &&
    context.width >= 700;

/// The width of the list beside the page.
double moreSplitListWidth(BuildContext context) =>
    (context.width * .36).clamp(300.0, 380.0);

/// Where More's pages open on a wide screen, and which row is showing.
class MoreSplitScope extends InheritedNotifier<ValueNotifier<String?>> {
  const MoreSplitScope({
    super.key,
    required this.pane,
    required this.list,
    required ValueNotifier<String?> selected,
    required super.child,
  }) : super(notifier: selected);

  /// The navigator on the right.
  final GlobalKey<NavigatorState> pane;

  /// Inside the list on the left: what it opens replaces the page on the
  /// right. Inside the page, a page it opens goes on top of it.
  final bool list;

  static MoreSplitScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MoreSplitScope>();

  /// The row [id] is the page on the right.
  static bool selected(BuildContext context, String id) =>
      maybeOf(context)?.notifier?.value == id;

  /// The navigator a page opened from [context] goes on, when More is split.
  /// From the list, that page replaces what the right side shows.
  static NavigatorState? navigatorFor(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<MoreSplitScope>();
    final pane = scope?.pane.currentState;
    if (scope == null || pane == null) return null;
    if (scope.list) _MorePane._observers[pane]?.expect(replace: true);
    return pane;
  }

  /// A context on the right side, for a callback a row hands its page: what
  /// it opens then goes on top of that page, not in its place.
  static BuildContext? paneContext(BuildContext context) => context
      .getInheritedWidgetOfExactType<MoreSplitScope>()
      ?.pane
      .currentContext;
}

/// Opens [page] for the row [id]: on the right when More is split,
/// otherwise as [otherwise] does (its route, pushed over the list).
void openMorePage(
  BuildContext context,
  String id, {
  required Widget page,
  required VoidCallback otherwise,
}) {
  final scope = context.getInheritedWidgetOfExactType<MoreSplitScope>();
  final pane = scope?.pane.currentState;
  if (scope == null || pane == null || !scope.list) {
    otherwise();
    return;
  }
  markMoreRow(context, id);
  _MorePane._observers[pane]?.expect(replace: true);
  pane.push(_MorePane.route(page));
}

/// Marks [id] as the row whose page is on the right, once a page opens
/// there now; a row that opens nothing there (Share) stays unmarked.
void markMoreRow(BuildContext context, String id) {
  final scope = context.getInheritedWidgetOfExactType<MoreSplitScope>();
  final pane = scope?.pane.currentState;
  if (!(scope?.list ?? false) || pane == null) return;
  _MorePane._observers[pane]?.expect(row: id);
}

/// A settings route that, pushed from inside More's split, opens its page
/// on the right instead of over the whole screen.
mixin MorePaneRoute on GoRouteData {
  Widget get morePaneScreen;

  @override
  Future<T?> push<T>(BuildContext context) {
    final pane = MoreSplitScope.navigatorFor(context);
    if (pane == null) return super.push<T>(context);
    return pane.push<T>(_MorePane.route<T>(morePaneScreen));
  }
}

/// The list beside a navigator for its pages.
class MoreSplitView extends StatefulWidget {
  const MoreSplitView({super.key, required this.list});

  final Widget list;

  @override
  State<MoreSplitView> createState() => _MoreSplitViewState();
}

class _MoreSplitViewState extends State<MoreSplitView> {
  final _pane = GlobalKey<NavigatorState>(debugLabel: 'morePane');
  final _selected = ValueNotifier<String?>(null);
  late final _routes = _MorePane(onOpened: (id) => _selected.value = id);

  @override
  void dispose() {
    _selected.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: moreSplitListWidth(context),
          child: MoreSplitScope(
            pane: _pane,
            list: true,
            selected: _selected,
            child: widget.list,
          ),
        ),
        VerticalDivider(width: 1, thickness: 1, color: colors.outlineVariant),
        Expanded(
          child: MoreSplitScope(
            pane: _pane,
            list: false,
            selected: _selected,
            // The page frame gives its start margin to the list only; the
            // pane's pages need the same room after the divider.
            child: Padding(
              padding: EdgeInsetsDirectional.only(
                start: isOnDesktopPage(context) ? kDesktopPageInset : 0,
              ),
              // Its own back stack: a page opened from a page goes on top,
              // and back returns to it, as on a phone.
              child: SideControlsStay(
                child: HeroControllerScope.none(
                  child: Navigator(
                    key: _pane,
                    observers: [_routes],
                    onGenerateInitialRoutes: (_, _) => [
                      _MorePane.route(const _NothingChosen()),
                    ],
                    onDidRemovePage: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The right side's routes. A page opened from the list replaces all of
/// them, so it is the first page: nothing to go back to, the list is there.
class _MorePane extends NavigatorObserver {
  _MorePane({required this.onOpened});

  final ValueChanged<String> onOpened;
  final _stack = <Route<dynamic>>[];

  /// The row the next page belongs to, and whether it replaces the rest.
  String? _row;
  bool _replace = false;

  static final _observers = Expando<_MorePane>();

  static PageRoute<T> route<T>(Widget page) => PageRouteBuilder<T>(
    pageBuilder: (context, _, _) => page,
    // A row's page swaps in place, as iPadOS Settings does; a quick fade so
    // it doesn't jump.
    transitionDuration: const Duration(milliseconds: 160),
    reverseTransitionDuration: const Duration(milliseconds: 120),
    transitionsBuilder: (context, animation, _, child) => context.reduceMotion
        ? child
        : FadeTransition(opacity: animation, child: child),
  );

  /// The next push, from the list, if one comes this frame.
  void expect({String? row, bool? replace}) {
    if (row != null) _row = row;
    if (replace != null) _replace = replace;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _row = null;
      _replace = false;
    });
  }

  static bool isFirstPage(BuildContext context) {
    final route = ModalRoute.of(context);
    final pane = context.findAncestorStateOfType<NavigatorState>();
    final observer = pane == null ? null : _observers[pane];
    if (route == null || observer == null) return false;
    return observer._stack.isNotEmpty && observer._stack.first == route;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    final navigator = this.navigator;
    if (navigator != null) _observers[navigator] = this;
    _stack.add(route);
    if (_row case final id?) {
      _row = null;
      onOpened(id);
    }
    if (_replace && navigator != null) {
      _replace = false;
      // The new page comes in over the old ones, which then go quietly.
      final below = _stack.sublist(0, _stack.length - 1);
      Future.microtask(() {
        for (final old in below.reversed) {
          if (old.isActive) navigator.removeRoute(old);
        }
      });
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _stack.remove(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _stack.remove(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final at = oldRoute == null ? -1 : _stack.indexOf(oldRoute);
    if (at >= 0 && newRoute != null) _stack[at] = newRoute;
  }
}

/// Whether [context] is the first page on More's right side, which shows no
/// back button: the list beside it is the way back.
bool isFirstMorePanePage(BuildContext context) =>
    MoreSplitScope.maybeOf(context)?.list == false &&
    _MorePane.isFirstPage(context);

/// The right side before a row is chosen.
class _NothingChosen extends StatelessWidget {
  const _NothingChosen();

  @override
  Widget build(BuildContext context) {
    final grey = context.colorScheme.onSurfaceVariant;
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              FluentIcons.settings_48_regular,
              size: 56,
              color: grey.withValues(alpha: .5),
            ),
            const SizedBox(height: 12),
            Text(
              localText(
                context,
                'Choose a setting on the left',
                'Pilih pengaturan di kiri',
              ),
              style: TextStyle(color: grey, fontSize: 15),
            ),
          ],
        ),
      ),
    );
  }
}
