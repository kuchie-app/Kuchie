import 'package:material_ui/material_ui.dart';

import '../../utils/extensions/custom_extensions.dart';
import '../shell/top_tabs.dart';
import '../shrink_to_fit.dart';
import 'apple_glass_capability.dart';

class ApplePageTitle extends StatelessWidget {
  const ApplePageTitle(this.text, {super.key, this.onCloud});

  final String text;

  /// Set while a server is connected: a cloud after the title that opens the
  /// Sync page.
  final VoidCallback? onCloud;

  /// [AppBar.centerTitle] for a tab's page: tabs in the middle, a large title
  /// at the start.
  static bool? centered(BuildContext context) =>
      TopTabsScope.maybeOf(context) != null
      ? true
      : supportsAppleGlass(context)
      ? false
      : null;

  @override
  Widget build(BuildContext context) {
    // On a phone on its side the tabs name the page. A page opened on top of
    // a tab keeps its own title. No cloud: it would push the tabs aside on
    // some pages only.
    final tabs = TopTabsScope.maybeOf(context);
    if (tabs != null && (ModalRoute.of(context)?.isFirst ?? true)) {
      return tabs;
    }
    final cloud = switch (onCloud) {
      final open? => _CloudButton(onPressed: open),
      null => null,
    };
    if (!supportsAppleGlass(context)) {
      if (cloud == null) return Text(text);
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: Text(text)),
          cloud,
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // "Perpustakaan" has little room beside the cloud and three buttons.
        Flexible(
          child: ShrinkToFit(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.textTheme.headlineMedium?.copyWith(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.9,
                height: 1.15,
              ),
            ),
          ),
        ),
        ?cloud,
      ],
    );
  }
}

/// The cloud 8 pt after the title, in the title's colour, as a button no
/// taller than the title so the title does not move.
class _CloudButton extends StatelessWidget {
  const _CloudButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onPressed,
    tooltip: context.l10n.sync,
    icon: const Icon(Icons.cloud_outlined, size: 21),
    style: IconButton.styleFrom(
      foregroundColor: IconTheme.of(context).color,
      fixedSize: const Size(37, 32),
      minimumSize: const Size(37, 32),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: const StadiumBorder(),
    ),
  );
}
