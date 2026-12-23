import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../utils/platform/platform_runtime.dart';
import '../../../../../utils/theme/android_theme.dart';
import '../../../../../utils/theme/brand.dart';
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
  });

  final Widget title;
  final List<Widget> actions;
  final ValueListenable<double> scrollOffset;
  final bool coverBehindBar;
  final bool twoColumn;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surface = theme.scaffoldBackgroundColor;
    // Without glass buttons the page cannot pass behind the bar: it fills
    // and takes the title over once the page's own is on its way out.
    final fills = isAndroidRuntime && !twoColumn;
    final filled = theme.colorScheme.surfaceContainer;
    return ValueListenableBuilder<double>(
      valueListenable: scrollOffset,
      builder: (context, offset, _) {
        final t = (offset / 160).clamp(0.0, 1.0);
        final fill = fills ? ((offset - 40) / 60).clamp(0.0, 1.0) : 0.0;
        return detailNavigationBar(
          context,
          (leading) => AppBar(
            leading: leading,
            // One column: no bar to scroll under; the page passes behind the
            // floating buttons and the title stays in the page itself.
            backgroundColor: twoColumn
                ? surface
                : filled.withValues(alpha: fill),
            elevation: 0,
            scrolledUnderElevation: 0,
            systemOverlayStyle: coverBehindBar && t < .55
                ? isAndroidRuntime
                      ? androidSystemBars(
                          theme.brightness,
                        ).copyWith(statusBarIconBrightness: Brightness.light)
                      : SystemUiOverlayStyle.light
                : null,
            flexibleSpace: twoColumn || t >= 1 || fill > 0
                ? null
                : DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          OnImage.shadow.withValues(alpha: .45 * (1 - t)),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
            title: twoColumn
                ? title
                : fill > 0
                ? Opacity(opacity: fill, child: title)
                : null,
            actions: actions,
          ),
        );
      },
    );
  }
}
