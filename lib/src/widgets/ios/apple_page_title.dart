import 'package:material_ui/material_ui.dart';

import '../../utils/extensions/custom_extensions.dart';
import '../shell/top_tabs.dart';
import 'apple_glass_capability.dart';

class ApplePageTitle extends StatelessWidget {
  const ApplePageTitle(this.text, {super.key, this.cloud = false});

  final String text;
  final bool cloud;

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
    // a tab keeps its own title.
    final tabs = TopTabsScope.maybeOf(context);
    if (tabs != null && (ModalRoute.of(context)?.isFirst ?? true)) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (cloud)
            const ExcludeSemantics(child: Icon(Icons.cloud_outlined, size: 21)),
          Flexible(child: tabs),
        ],
      );
    }
    if (!supportsAppleGlass(context)) return Text(text);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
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
        if (cloud) ...[
          const SizedBox(width: 8),
          const ExcludeSemantics(child: Icon(Icons.cloud_outlined, size: 21)),
        ],
      ],
    );
  }
}
