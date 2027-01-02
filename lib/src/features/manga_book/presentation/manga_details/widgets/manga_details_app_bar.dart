import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../utils/platform/platform_runtime.dart';
import '../../../../../utils/theme/android_theme.dart';
import '../../../../../utils/theme/brand.dart';
import '../../../../../widgets/ios/side_bar.dart';
import '../../../../../widgets/shell/detail_navigation_shell_screen.dart';

class MangaDetailsAppBar extends StatelessWidget
    implements PreferredSizeWidget {
  const MangaDetailsAppBar({
    super.key,
    required this.title,
    required this.actions,
    required this.scrollOffset,
    required this.coverBehindBar,
    this.twoColumn = false,
    this.aside = false,
  });

  final Widget title;
  final List<Widget> actions;
  final ValueListenable<double> scrollOffset;
  final bool coverBehindBar;
  final bool twoColumn;

  /// The buttons are in the strip beside the page, so one column needs no bar,
  /// only some room above the cover.
  final bool aside;

  @override
  Size get preferredSize => Size.fromHeight(_height);

  double get _height => aside && !twoColumn ? 12 : kToolbarHeight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surface = theme.scaffoldBackgroundColor;
    // Without glass buttons the page cannot pass behind the bar: it fills
    // and takes the title over once the page's own is on its way out.
    final fills = isAndroidRuntime && !twoColumn;
    final filled = theme.colorScheme.surfaceContainer;
    double shade(double offset) => (offset / 160).clamp(0.0, 1.0);
    double fill(double offset) =>
        fills ? ((offset - 40) / 60).clamp(0.0, 1.0) : 0.0;
    // Only the shade and the fill follow every step of the scrolling. The bar
    // and its native glass buttons stay as they are: built again in every
    // frame, they were most of the work of scrolling a series.
    Widget bar(List<Widget> actions) => _Derived<bool>(
      source: scrollOffset,
      of: (offset) => coverBehindBar && shade(offset) < .55,
      builder: (context, overCover) {
        AppBar build(Widget? leading) => AppBar(
          leading: leading,
          automaticallyImplyLeading: !aside,
          toolbarHeight: _height,
          // One column: no bar to scroll under; the page passes behind the
          // floating buttons and the title stays in the page itself.
          backgroundColor: twoColumn ? surface : Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          systemOverlayStyle: overCover
              ? isAndroidRuntime
                    ? androidSystemBars(
                        theme.brightness,
                      ).copyWith(statusBarIconBrightness: Brightness.light)
                    : SystemUiOverlayStyle.light
              : null,
          flexibleSpace: twoColumn
              ? null
              : ValueListenableBuilder<double>(
                  valueListenable: scrollOffset,
                  builder: (context, offset, _) => DecoratedBox(
                    decoration: fill(offset) > 0
                        ? BoxDecoration(
                            color: filled.withValues(alpha: fill(offset)),
                          )
                        : BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                OnImage.shadow.withValues(
                                  alpha: .45 * (1 - shade(offset)),
                                ),
                                Colors.transparent,
                              ],
                            ),
                          ),
                    child: const SizedBox.expand(),
                  ),
                ),
          title: twoColumn
              ? title
              : fills
              ? ValueListenableBuilder<double>(
                  valueListenable: scrollOffset,
                  builder: (context, offset, title) => fill(offset) > 0
                      ? Opacity(opacity: fill(offset), child: title)
                      : const SizedBox.shrink(),
                  child: title,
                )
              : null,
          actions: actions,
        );
        return aside ? build(null) : detailNavigationBar(context, build);
      },
    );
    if (!aside) return bar(actions);
    // Around the part that follows the scrolling, so the strip is not drawn
    // again for every step of it.
    return SideControls(
      leading: detailNavigationBackButton(context),
      actions: actions,
      plain: twoColumn,
      builder: (context, _, actions) => bar(actions),
    );
  }
}

/// Builds again only when what [of] makes of [source] changes.
class _Derived<T> extends StatefulWidget {
  const _Derived({
    required this.source,
    required this.of,
    required this.builder,
  });

  final ValueListenable<double> source;
  final T Function(double value) of;
  final Widget Function(BuildContext context, T value) builder;

  @override
  State<_Derived<T>> createState() => _DerivedState<T>();
}

class _DerivedState<T> extends State<_Derived<T>> {
  late T _value = widget.of(widget.source.value);

  @override
  void initState() {
    super.initState();
    widget.source.addListener(_follow);
  }

  @override
  void didUpdateWidget(_Derived<T> old) {
    super.didUpdateWidget(old);
    if (old.source != widget.source) {
      old.source.removeListener(_follow);
      widget.source.addListener(_follow);
    }
    _value = widget.of(widget.source.value);
  }

  @override
  void dispose() {
    widget.source.removeListener(_follow);
    super.dispose();
  }

  void _follow() {
    final value = widget.of(widget.source.value);
    if (value != _value) setState(() => _value = value);
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _value);
}
