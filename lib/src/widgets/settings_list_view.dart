import 'package:material_ui/material_ui.dart';

/// A [ListView] for settings pages that is built the same with and without
/// [padding]. A plain one wraps its rows differently without, and a page has
/// padding only in the settings window: folding a phone made every row anew,
/// which lost what was typed in it and broke a dialog opened from it.
class SettingsListView extends ListView {
  SettingsListView({
    super.key,
    super.controller,
    super.physics,
    super.shrinkWrap,
    super.padding,
    super.keyboardDismissBehavior,
    super.children,
  });

  @override
  List<Widget> buildSlivers(BuildContext context) {
    final media = MediaQuery.of(context);
    final padding = this.padding;
    return [
      SliverPadding(
        padding: padding ?? media.padding.copyWith(left: 0, right: 0),
        sliver: MediaQuery(
          data: padding != null
              ? media
              : media.copyWith(
                  padding: media.padding.copyWith(top: 0, bottom: 0),
                ),
          child: buildChildLayout(context),
        ),
      ),
    ];
  }
}
