// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:math' as math;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/platform/platform_runtime.dart';
import '../../../../utils/text_width.dart';
import '../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../../widgets/ios/ios_settings_group_scope.dart';
import '../../search/settings_highlight_target.dart';

/// Settings lists draw as iOS's own Settings app does on iPhone and iPad:
/// rounded groups without a border, hairlines that start at the text, and
/// small grey headings.
bool settingsUseIOSGroups(BuildContext context) =>
    !kIsWeb && Theme.of(context).platform == TargetPlatform.iOS;

/// Android lists draw as Android 16's own Settings does: every row a tile of
/// its own, close together, with only the group's outer corners fully round.
bool get settingsUseAndroidGroups => isAndroidRuntime;

/// A row's coloured icon: on iOS a white glyph on a rounded square, on
/// Android a deep glyph on a soft circle of the same colour.
class SettingsIconTile extends StatelessWidget {
  const SettingsIconTile({super.key, required this.icon, required this.color});

  static double get size => settingsUseAndroidGroups ? 40 : 30;

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    if (settingsUseAndroidGroups) {
      final dark = Theme.of(context).brightness == Brightness.dark;
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Color.lerp(color, dark ? Colors.black : Colors.white, .72),
        ),
        alignment: Alignment.center,
        child: Icon(
          icon,
          size: 22,
          color: Color.lerp(color, dark ? Colors.white : Colors.black, .5),
        ),
      );
    }
    return _square();
  }

  Widget _square() => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(7),
    ),
    alignment: Alignment.center,
    child: Icon(icon, size: 19, color: Colors.white),
  );
}

/// The colours of the More rows, as iOS Settings colours its own.
abstract final class SettingsTint {
  static const gray = Color(0xFF8E8E93);
  static const darkGray = Color(0xFF636366);
  static const blue = Color(0xFF0A84FF);
  static const red = Color(0xFFFF3B30);
  static const green = Color(0xFF34C759);
  static const mint = Color(0xFF00C7BE);
  static const cyan = Color(0xFF32ADE6);
  static const orange = Color(0xFFFF9500);
  static const purple = Color(0xFFAF52DE);
  static const indigo = Color(0xFF5856D6);
  static const pink = Color(0xFFFF2D55);
  static const teal = Color(0xFF30B0C7);
}

/// Fixed colours of the small drawings on settings pages (a printed page
/// with a speech bubble), the same in light and dark like iOS' own art.
abstract final class SettingsArt {
  static const paper = Color(0xFFE5E5EA);
  static const ink = Color(0xFF1C1C1E);
  static const bubble = Color(0xFFFFFFFF);
}

/// The chevron of a row with its own icon or colour off iOS. On iOS it is
/// the one every row has, and on Android left out, as [SettingsChevron] is.
class RowChevron extends StatelessWidget {
  const RowChevron({
    super.key,
    this.icon = FluentIcons.chevron_right_24_regular,
    this.color,
  });

  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) => settingsUseAndroidGroups
      ? const SizedBox.shrink()
      : settingsUseIOSGroups(context)
      ? const SettingsChevron()
      : Icon(icon, color: color);
}

/// The chevron of a row that opens a page: small and grey on iOS, and left
/// out on Android, whose own lists have none.
class SettingsChevron extends StatelessWidget {
  const SettingsChevron({super.key});

  @override
  Widget build(BuildContext context) => settingsUseAndroidGroups
      ? const SizedBox.shrink()
      : settingsUseIOSGroups(context)
      ? Icon(
          FluentIcons.chevron_right_16_regular,
          size: 18,
          color: context.theme.colorScheme.onSurfaceVariant.withValues(
            alpha: .6,
          ),
        )
      : const Icon(FluentIcons.chevron_right_24_regular);
}

/// A row's current value at its end, as iOS Settings shows it: grey text and
/// a chevron, or ⌃⌄ when the row opens a menu in place.
class SettingsValue extends StatelessWidget {
  const SettingsValue(
    this.value, {
    super.key,
    this.menu = false,
    this.maxWidth = 170,
    this.style,
  });

  final String value;
  final bool menu;

  /// Grey unless given, such as for a filter that is on.
  final TextStyle? style;

  /// The widest the text gets; see [fitting].
  final double maxWidth;

  /// At most 170, and under half of a narrow row (the iPad's More list), so
  /// the row's title keeps room and never wraps a letter per line.
  static double fitting(double rowWidth) => math.min(170, rowWidth * .4);

  /// Whether the longest word of [title] fits beside [value] in a row whose
  /// text starts at [textStart]. Where it doesn't, the value goes under the
  /// title instead of breaking the word.
  static bool fitsBeside(
    BuildContext context, {
    required String title,
    required String value,
    required double rowWidth,
    required double textStart,
  }) {
    final theme = Theme.of(context);
    final word = measureText(
      context,
      title,
      theme.listTileTheme.titleTextStyle ?? theme.textTheme.bodyLarge,
    ).word;
    final shown = measureText(
      context,
      value,
      theme.textTheme.labelSmall?.copyWith(fontSize: size),
    ).line;
    const gap = 16;
    const end = 24;
    return textStart +
            word +
            gap +
            math.min(fitting(rowWidth), shown) +
            arrow +
            end <=
        rowWidth;
  }

  static const size = 16.0;

  /// The arrow after the value, with the gap before it.
  static const arrow = 24.0;

  @override
  Widget build(BuildContext context) {
    final grey = context.theme.colorScheme.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style ?? TextStyle(color: grey, fontSize: size),
          ),
        ),
        const SizedBox(width: 6),
        SettingsValueArrow(menu: menu),
      ],
    );
  }
}

/// The end of a row with a value: a chevron, or ⌃⌄ for a menu in place.
class SettingsValueArrow extends StatelessWidget {
  const SettingsValueArrow({super.key, this.menu = false});

  final bool menu;

  @override
  Widget build(BuildContext context) => menu
      ? Icon(
          FluentIcons.chevron_up_down_16_regular,
          size: 16,
          color: context.theme.colorScheme.onSurfaceVariant,
        )
      : const SettingsChevron();
}

/// A row that shows its current choice: under the title, or on iOS grey at
/// the row's end with a chevron.
class SettingsChoiceTile extends StatelessWidget {
  const SettingsChoiceTile({
    super.key,
    required this.title,
    required this.value,
    required this.onTap,
    this.leading,
  });

  final String title;
  final String? value;
  final VoidCallback? onTap;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final value = this.value;
    if (IOSSettingsGroupScope.of(context)) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final beside =
              value != null &&
              SettingsValue.fitsBeside(
                context,
                title: title,
                value: value,
                rowWidth: constraints.maxWidth,
                textStart: 16,
              );
          return ListTile(
            title: Text(title),
            subtitle: value == null || beside
                ? null
                : Text(
                    value,
                    style: TextStyle(
                      color: context.theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
            trailing: beside
                ? SettingsValue(
                    value,
                    maxWidth: SettingsValue.fitting(constraints.maxWidth),
                  )
                : const SettingsChevron(),
            onTap: onTap,
          );
        },
      );
    }
    return ListTile(
      leading: leading,
      title: Text(title),
      subtitle: value == null ? null : Text(value),
      onTap: onTap,
    );
  }
}

/// A row that does something at once, in the accent colour and without a
/// chevron, as iOS Settings draws "Sign Out" or "Back Up Now".
class SettingsActionRow extends StatelessWidget {
  const SettingsActionRow({
    super.key,
    required this.title,
    required this.onTap,
    this.destructive = false,
    this.busy = false,
  });

  final String title;
  final VoidCallback? onTap;
  final bool destructive;

  /// Working: a small spinner at the row's end.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colorScheme;
    return ListTile(
      title: Text(
        title,
        style: TextStyle(
          color: busy
              ? colors.onSurfaceVariant
              // Not tappable yet: dimmed, like a disabled iOS button.
              : onTap == null
              ? colors.onSurface.withValues(alpha: 0.38)
              : destructive
              ? colors.error
              : colors.primary,
        ),
      ),
      trailing: busy
          ? SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: colors.primary,
              ),
            )
          : null,
      onTap: onTap,
    );
  }
}

/// A text field as a row of a group, as iOS Settings draws one: no box, an
/// optional label at the start, and room at the end for a small button.
class SettingsTextFieldRow extends StatelessWidget {
  const SettingsTextFieldRow({
    super.key,
    required this.controller,
    this.fieldKey,
    this.label,
    this.hint,
    this.obscure = false,
    this.keyboardType,
    this.onChanged,
    this.onSubmitted,
    this.trailing,
    this.minLines,
    this.maxLines = 1,
    this.enabled = true,
    this.focusNode,
    this.autofocus = false,
    this.autofillHints = const [],
    this.textInputAction,
  });

  final TextEditingController controller;
  final Key? fieldKey;
  final String? label;
  final String? hint;
  final bool obscure;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final Widget? trailing;
  final int? minLines;
  final int? maxLines;
  final bool enabled;
  final FocusNode? focusNode;
  final bool autofocus;

  /// What the phone's password manager may fill in here.
  final Iterable<String> autofillHints;
  final TextInputAction? textInputAction;

  @override
  Widget build(BuildContext context) {
    final label = this.label;
    final field = TextField(
      key: fieldKey,
      controller: controller,
      enabled: enabled,
      focusNode: focusNode,
      autofocus: autofocus,
      autofillHints: autofillHints,
      textInputAction: textInputAction,
      // iOS's smart punctuation turns ' " and -- into other marks, which a
      // password or key doesn't have.
      smartQuotesType: SmartQuotesType.disabled,
      smartDashesType: SmartDashesType.disabled,
      obscureText: obscure,
      keyboardType: keyboardType,
      autocorrect: false,
      enableSuggestions: false,
      minLines: minLines,
      maxLines: obscure ? 1 : maxLines,
      style: const TextStyle(fontSize: 17),
      decoration: InputDecoration(
        hintText: hint,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        disabledBorder: InputBorder.none,
        filled: false,
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
      ),
      onChanged: onChanged,
      onSubmitted: onSubmitted,
    );
    final row = Padding(
      padding: EdgeInsetsDirectional.only(
        start: 16,
        end: trailing == null ? 16 : 4,
      ),
      child: Row(
        children: [
          if (label != null) ...[
            ExcludeSemantics(
              child: Text(label, style: const TextStyle(fontSize: 17)),
            ),
            const SizedBox(width: 16),
          ],
          Expanded(
            // The label is read with the field.
            child: label == null
                ? field
                : Semantics(label: label, child: field),
          ),
          ?trailing,
        ],
      ),
    );
    return row;
  }
}

/// A page's main action on iOS: a round, full-width button, flat.
class SettingsPillButton extends StatelessWidget {
  const SettingsPillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.destructive = false,
    this.child,
  });

  final String label;
  final VoidCallback? onPressed;

  /// Red, for an action that removes something for good.
  final bool destructive;

  /// Shown instead of [label], such as a spinner while it works.
  final Widget? child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      16,
      16,
      16,
      0,
    ).onDesktopPageLine(context),
    child: FilledButton(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(50),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        elevation: 0,
        backgroundColor: destructive ? context.theme.colorScheme.error : null,
        foregroundColor: destructive ? context.theme.colorScheme.onError : null,
      ),
      onPressed: onPressed,
      child: child ?? Text(label),
    ),
  );
}

/// One choice of several, ticked in the accent colour when picked, as iOS
/// Settings lists them.
class SettingsCheckRow extends StatelessWidget {
  const SettingsCheckRow({
    super.key,
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(title),
    subtitle: subtitle == null ? null : Text(subtitle!),
    trailing: selected
        ? Icon(
            FluentIcons.checkmark_20_filled,
            color: context.theme.colorScheme.primary,
          )
        : null,
    selected: false,
    onTap: onTap,
  );
}

/// Grey text under a group, where iOS Settings explains a switch.
class SettingsGroupFooter extends StatelessWidget {
  const SettingsGroupFooter(this.text, {super.key, this.color});

  final String text;

  /// Grey unless given, such as for a test's result.
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(32, 7, 32, 0).onDesktopPageLine(context),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 13,
        height: 1.35,
        color: color ?? context.theme.colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

/// A row widget that may draw iOS Settings' coloured tile, so the line under
/// it starts where its text does.
abstract interface class SettingsTintedRow {
  Color? get tint;
}

/// A row whose text starts past something of its own at the edge, such as a
/// small icon.
abstract interface class SettingsIndentedRow {
  double get textStart;
}

class SettingsGroupRow extends StatelessWidget implements SettingsTintedRow {
  const SettingsGroupRow({
    super.key,
    this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.value,
    this.menu = false,
    this.tint,
    this.selected = false,
    required this.onTap,
  });

  /// None: the text starts at the edge, as on iOS Settings' inner pages.
  final IconData? icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;

  /// Shown grey at the end with a chevron; [menu] swaps that for ⌃⌄.
  final String? value;
  final bool menu;

  /// Draws [icon] white on a square of this colour, as iOS Settings does.
  @override
  final Color? tint;
  final VoidCallback onTap;

  /// Its page is the one open beside the list (More on a wide screen).
  final bool selected;

  /// Where the text starts, so the line above the next row starts there too.
  static double textStart(BuildContext context, Widget row) => switch (row) {
    SettingsIndentedRow(:final textStart) => textStart,
    SettingsHighlightTarget(:final child) => textStart(context, child),
    SettingsTintedRow(tint: _?) when settingsUseIOSGroups(context) =>
      16 + SettingsIconTile.size + 14,
    SettingsGroupRow(tint: _?) => 16 + SettingsIconTile.size + 14,
    SettingsImageRow() => 16 + SettingsImageRow.imageSize + 14,
    SettingsGroupRow(icon: null) => 16,
    SettingsGroupRow() when settingsUseIOSGroups(context) => 16,
    SettingsGroupRow() => 72,
    _ => 16,
  };

  @override
  Widget build(BuildContext context) {
    final value = this.value;
    if (value == null) return _tile(context, 170);
    return LayoutBuilder(
      builder: (context, constraints) => _tile(
        context,
        SettingsValue.fitting(constraints.maxWidth),
        beside: SettingsValue.fitsBeside(
          context,
          title: title,
          value: value,
          rowWidth: constraints.maxWidth,
          textStart: textStart(context, this),
        ),
      ),
    );
  }

  Widget _tile(BuildContext context, double valueWidth, {bool beside = true}) {
    final tint = this.tint;
    final icon = this.icon;
    final colors = context.theme.colorScheme;
    // Android keeps a row's value under its title.
    final below =
        (settingsUseAndroidGroups || !beside) && this.subtitle == null;
    final value = below ? null : this.value;
    final subtitle = below ? this.value : this.subtitle;
    return ListTile(
      // iOS inner pages: only a coloured tile is drawn.
      leading:
          icon == null || (tint == null && IOSSettingsGroupScope.of(context))
          ? null
          : tint != null
          ? SettingsIconTile(icon: icon, color: tint)
          : Icon(icon, color: colors.onSurfaceVariant),
      minLeadingWidth: tint != null ? 0 : null,
      horizontalTitleGap: tint != null ? 14 : null,
      title: Text(title),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle,
              style: settingsUseIOSGroups(context)
                  ? TextStyle(color: colors.onSurfaceVariant)
                  : null,
            ),
      // A value brings its own chevron (or ⌃⌄) after it.
      trailing: value != null
          ? SettingsValue(value, menu: menu, maxWidth: valueWidth)
          : beside || settingsUseAndroidGroups
          ? trailing
          : trailing ?? SettingsValueArrow(menu: menu),
      selected: selected,
      selectedColor: colors.primary,
      selectedTileColor: colors.primary.withValues(alpha: .14),
      onTap: onTap,
    );
  }
}

/// A row led by a picture instead of a glyph, such as a source's icon: as
/// big as an icon tile and rounded like one, so it lines up with them.
class SettingsImageRow extends StatelessWidget {
  const SettingsImageRow({
    super.key,
    required this.image,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
  });

  static const imageSize = 36.0;

  final Widget image;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final subtitle = this.subtitle;
    return ListTile(
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: SizedBox.square(dimension: imageSize, child: image),
      ),
      minLeadingWidth: 0,
      horizontalTitleGap: 14,
      title: Text(title),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle,
              style: TextStyle(
                color: context.theme.colorScheme.onSurfaceVariant,
              ),
            ),
      trailing: trailing,
      onTap: onTap,
    );
  }
}

class SettingsGroupCard extends StatelessWidget {
  const SettingsGroupCard({
    super.key,
    required this.children,
    this.inset,
    this.radius = 26,
    this.goesOn = false,
    this.carriesOn = false,
  });

  /// The group's [rows] in cards of 30 that read as one, for a list that can
  /// hold thousands: the page then builds only those in view.
  static List<Widget> parts(List<Widget> rows) => [
    for (var i = 0; i < rows.length; i += 30)
      SettingsGroupCard(
        carriesOn: i > 0,
        goesOn: i + 30 < rows.length,
        children: rows.sublist(i, math.min(i + 30, rows.length)),
      ),
  ];

  final List<Widget> children;

  /// More of the group follows in the next card.
  final bool goesOn;

  /// The group began in the card before.
  final bool carriesOn;

  /// Room at each side. Null is a settings page's own; a page that already has
  /// side margins passes 0.
  final double? inset;

  /// How round the group is on iOS.
  final double radius;

  @override
  Widget build(BuildContext context) {
    final ios = settingsUseIOSGroups(context);
    final theme = context.theme;
    if (settingsUseAndroidGroups) {
      return Padding(
        padding: switch (inset) {
          final inset? => EdgeInsets.symmetric(horizontal: inset),
          null => const EdgeInsets.symmetric(
            horizontal: 16,
          ).onDesktopPageLine(context),
        },
        child: Column(
          spacing: 2,
          children: [
            if (carriesOn) const SizedBox.shrink(),
            for (final (i, child) in children.indexed)
              Material(
                color: theme.colorScheme.surfaceContainer,
                clipBehavior: Clip.antiAlias,
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(i == 0 && !carriesOn ? 20 : 4),
                  bottom: Radius.circular(
                    i == children.length - 1 && !goesOn ? 20 : 4,
                  ),
                ),
                child: child,
              ),
          ],
        ),
      );
    }
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0 || carriesOn) {
        rows.add(
          ios
              ? Divider(
                  height: .5,
                  thickness: .5,
                  indent: SettingsGroupRow.textStart(context, children[i]),
                  color: theme.colorScheme.onSurface.withValues(alpha: .14),
                )
              : const Divider(),
        );
      }
      rows.add(children[i]);
    }
    return Padding(
      padding: switch (inset) {
        final inset? => EdgeInsets.symmetric(horizontal: inset),
        null => EdgeInsets.symmetric(
          horizontal: ios ? 16 : 12,
        ).onDesktopPageLine(context),
      },
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        // iOS groups: rounder, and no outline.
        shape: ios
            ? RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(carriesOn ? 0 : radius),
                  bottom: Radius.circular(goesOn ? 0 : radius),
                ),
              )
            : null,
        child: ios
            // iOS: a grey press that fades on release, no ripple.
            ? Theme(
                data: theme.copyWith(
                  splashFactory: NoSplash.splashFactory,
                  highlightColor: theme.colorScheme.onSurface.withValues(
                    alpha: .1,
                  ),
                ),
                child: IOSSettingsGroupScope(child: Column(children: rows)),
              )
            : Column(children: rows),
      ),
    );
  }
}

class SettingsGroupHeading extends StatelessWidget {
  const SettingsGroupHeading({
    super.key,
    required this.label,
    this.first = false,
  });

  final String label;

  /// The first heading on a page sits closer to the app bar.
  final bool first;

  @override
  Widget build(BuildContext context) {
    final ios = settingsUseIOSGroups(context);
    final colors = context.theme.colorScheme;
    if (settingsUseAndroidGroups) {
      return Padding(
        padding: EdgeInsets.fromLTRB(
          32,
          first ? 8 : 24,
          16,
          8,
        ).onDesktopPageLine(context, top: first),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: colors.primary,
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(
        ios ? 32 : 28,
        first ? 8 : (ios ? 26 : 24),
        16,
        ios ? 7 : 8,
      ).onDesktopPageLine(context, top: first),
      child: Text(
        label,
        style: ios
            ? TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: colors.onSurfaceVariant,
              )
            : TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: colors.onSurface.withValues(alpha: 0.8),
              ),
      ),
    );
  }
}
