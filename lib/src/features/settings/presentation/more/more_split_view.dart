import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/motion/reduce_motion.dart';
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

  /// The navigator a page opened from [context] goes on, when More is split;
  /// from the list, the page on the right is cleared first.
  static NavigatorState? navigatorFor(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<MoreSplitScope>();
    final pane = scope?.pane.currentState;
    if (scope == null || pane == null) return null;
    if (scope.list) _MorePane.clear(pane);
    return pane;
  }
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
  // Cleared first: an empty right side unmarks the list.
  _MorePane.clear(pane);
  markMoreRow(context, id);
  pane.push(_MorePane.route(page));
}

/// Marks [id] as the row whose page is on the right, once a page opens
/// there now; a row that opens nothing there (Share) stays unmarked.
void markMoreRow(BuildContext context, String id) {
  final scope = context.getInheritedWidgetOfExactType<MoreSplitScope>();
  final pane = scope?.pane.currentState;
  if (!(scope?.list ?? false) || pane == null) return;
  final observer = _MorePane._observers[pane];
  if (observer == null) return;
  observer.pending = id;
  WidgetsBinding.instance.addPostFrameCallback((_) => observer.pending = null);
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
  final _routes = _MorePane();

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
            // Its own back stack: a page opened from a page goes on top, and
            // back returns to it, as on a phone.
            child: HeroControllerScope.none(
              child: Navigator(
                key: _pane,
                observers: [_routes],
                onGenerateInitialRoutes: (_, _) => [
                  _MorePane.route(const _NothingChosen(), placeholder: true),
                ],
                onDidRemovePage: (_) {},
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    _routes
      ..onEmpty = (() => _selected.value = null)
      ..onOpened = ((id) => _selected.value = id);
  }
}

/// The right side's routes: the first is "nothing chosen", which stays.
class _MorePane extends NavigatorObserver {
  final _stack = <Route<dynamic>>[];
  VoidCallback? onEmpty;
  ValueChanged<String>? onOpened;

  /// The row a page about to open belongs to.
  String? pending;
  bool _clearing = false;

  static final _observers = Expando<_MorePane>();

  static PageRoute<void> route(Widget page, {bool placeholder = false}) =>
      PageRouteBuilder<void>(
        settings: RouteSettings(name: placeholder ? _placeholder : null),
        pageBuilder: (context, _, _) => page,
        // A row's page swaps in place, as iPadOS Settings does; a quick
        // fade so it doesn't jump.
        transitionDuration: const Duration(milliseconds: 160),
        reverseTransitionDuration: const Duration(milliseconds: 120),
        transitionsBuilder: (context, animation, _, child) =>
            context.reduceMotion
            ? child
            : FadeTransition(opacity: animation, child: child),
      );

  static const _placeholder = 'more-split-nothing-chosen';

  /// Leaves only "nothing chosen", without animating the pages away.
  static void clear(NavigatorState pane) {
    final observer = _observers[pane];
    if (observer == null) return;
    // A row's page replaces the last one: the list stays marked meanwhile.
    observer._clearing = true;
    for (final route in observer._stack.skip(1).toList().reversed) {
      pane.removeRoute(route);
    }
    observer._clearing = false;
  }

  /// The first page on the right: it has no back button, the list is there.
  static bool isFirstPage(BuildContext context) {
    final route = ModalRoute.of(context);
    final pane = context.findAncestorStateOfType<NavigatorState>();
    final observer = pane == null ? null : _observers[pane];
    if (route == null || observer == null) return false;
    return observer._stack.length > 1 && observer._stack[1] == route;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (navigator case final navigator?) _observers[navigator] = this;
    _stack.add(route);
    if (pending case final id?) {
      pending = null;
      onOpened?.call(id);
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _removed(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _removed(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final at = oldRoute == null ? -1 : _stack.indexOf(oldRoute);
    if (at >= 0 && newRoute != null) _stack[at] = newRoute;
  }

  void _removed(Route<dynamic> route) {
    _stack.remove(route);
    if (_stack.length <= 1 && !_clearing) onEmpty?.call();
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
