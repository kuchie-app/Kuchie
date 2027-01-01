// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:math' as math;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/misc.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/settings/widgets/settings_group_card/settings_group_card.dart';
import '../../utils/extensions/custom_extensions.dart';
import '../../utils/motion/reduce_motion.dart';
import '../../utils/theme/brand.dart';
import '../compact_switch.dart';
import '../ios/apple_glass_popover.dart';
import 'panel_theme.dart';

const _side = 16.0;
const _iconSize = 22.0;
const _iconGap = 14.0;

double _textWidth(BuildContext context, String text, TextStyle? style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

TextStyle? _titleStyle(BuildContext context) =>
    context.theme.listTileTheme.titleTextStyle ??
    context.theme.textTheme.bodyLarge;

TextStyle? _valueStyle(BuildContext context) =>
    context.theme.textTheme.bodyLarge?.copyWith(
      color: context.theme.colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

/// A group of rows on a panel.
class PanelCard extends StatelessWidget {
  const PanelCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => children.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: SettingsGroupCard(
            inset: _side,
            radius: 20,
            children: children,
          ),
        );
}

/// The small grey name over a [PanelCard].
class PanelHeading extends StatelessWidget {
  const PanelHeading(this.text, {super.key, this.hint});

  final String text;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final style = context.theme.textTheme.bodyMedium?.copyWith(
      color: context.theme.colorScheme.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 6, 32, 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              text,
              style: style?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          if (hint case final hint?) Text(hint, style: style),
        ],
      ),
    );
  }
}

/// A row with its name and, at the end, its value: grey, or in the accent
/// colour while it narrows or changes something ([active]).
class PanelRow extends StatelessWidget implements SettingsIndentedRow {
  const PanelRow({
    super.key,
    this.icon,
    required this.title,
    this.subtitle,
    this.value,
    this.menu = false,
    this.active = false,
    this.chosen = false,
    this.destructive = false,
    this.trailing,
    bool? enabled,
    required this.onTap,
  }) : enabled = enabled ?? onTap != null;

  final IconData? icon;
  final String title;
  final String? subtitle;
  final String? value;

  /// Opens its choices in place (⌃⌄) instead of a page (›).
  final bool menu;
  final bool active;

  /// The one picked from a list: bold and in the accent colour.
  final bool chosen;
  final bool destructive;
  final Widget? trailing;

  /// Greyed out when false. A row without [onTap] is, unless its [trailing]
  /// takes the taps.
  final bool enabled;
  final VoidCallback? onTap;

  /// Where the text of a row with [icon] starts.
  static double textStartFor(IconData? icon) =>
      icon == null ? _side : _side + _iconSize + _iconGap;

  @override
  double get textStart => textStartFor(icon);

  @override
  Widget build(BuildContext context) {
    final value = this.value;
    if (value == null) return _tile(context, trailing: trailing);
    final colors = context.theme.colorScheme;
    final style = TextStyle(
      fontSize: SettingsValue.size,
      letterSpacing: 0,
      fontWeight: active ? FontWeight.w500 : FontWeight.w400,
      color: active ? context.theme.brightAccent : colors.onSurfaceVariant,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final needed = _textWidth(context, value, style) + 1;
        // Beside the name while both show whole. A long name may wrap for a
        // short value; a long value goes under the name rather than being
        // cut off.
        final room =
            width -
            textStart -
            _textWidth(context, title, _titleStyle(context)) -
            _side -
            SettingsValue.arrow -
            _side -
            8;
        final beside =
            needed <= room ||
            needed <= SettingsValue.fitting(width) &&
                SettingsValue.fitsBeside(
                  context,
                  title: title,
                  value: value,
                  rowWidth: width,
                  textStart: textStart,
                );
        return _tile(
          context,
          below: beside ? null : value,
          trailing: beside
              ? SettingsValue(value, menu: menu, maxWidth: needed, style: style)
              : SettingsValueArrow(menu: menu),
        );
      },
    );
  }

  Widget _tile(BuildContext context, {Widget? trailing, String? below}) {
    final theme = context.theme;
    final colors = theme.colorScheme;
    final color = destructive
        ? colors.error
        : chosen
        ? theme.brightAccent
        : null;
    final subtitle = below ?? this.subtitle;
    return Semantics(
      selected: chosen ? true : null,
      child: ListTile(
        leading: icon == null
            ? null
            : Icon(
                icon,
                size: _iconSize,
                color: destructive ? colors.error : colors.onSurfaceVariant,
              ),
        minLeadingWidth: _iconSize,
        horizontalTitleGap: icon == null ? null : _iconGap,
        title: Text(
          title,
          style: color == null
              ? null
              : TextStyle(
                  color: color,
                  fontWeight: chosen ? FontWeight.w600 : null,
                ),
        ),
        subtitle: subtitle == null
            ? null
            : Text(
                subtitle,
                // Dozens of chosen tags don't push the rest off the panel.
                maxLines: below == null ? null : 2,
                overflow: below == null ? null : TextOverflow.ellipsis,
                style: TextStyle(
                  color: below != null && active
                      ? theme.brightAccent
                      : colors.onSurfaceVariant,
                ),
              ),
        trailing: trailing,
        enabled: enabled,
        onTap: onTap,
      ),
    );
  }
}

/// One of several, ticked when chosen.
class PanelCheckRow extends StatelessWidget implements SettingsIndentedRow {
  const PanelCheckRow({
    super.key,
    this.icon,
    required this.title,
    this.subtitle,
    required this.chosen,
    required this.onTap,
    this.mark,
    this.markLabel,
  });

  final IconData? icon;
  final String title;
  final String? subtitle;
  final bool chosen;
  final VoidCallback? onTap;

  /// Instead of the tick, such as the direction a list is sorted in.
  final IconData? mark;

  /// Read aloud for [mark].
  final String? markLabel;

  @override
  double get textStart => PanelRow.textStartFor(icon);

  @override
  Widget build(BuildContext context) => PanelRow(
    icon: icon,
    title: title,
    subtitle: subtitle,
    chosen: chosen,
    trailing: chosen
        ? Icon(
            mark ?? FluentIcons.checkmark_20_filled,
            size: 20,
            color: context.theme.brightAccent,
            semanticLabel: markLabel,
          )
        : null,
    onTap: onTap,
  );
}

class PanelSwitchRow extends StatelessWidget implements SettingsIndentedRow {
  const PanelSwitchRow({
    super.key,
    this.icon,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData? icon;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  double get textStart => PanelRow.textStartFor(icon);

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: PanelRow(
      icon: icon,
      title: title,
      subtitle: subtitle,
      trailing: CompactSwitch(
        value: value,
        onChanged: onChanged,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onTap: onChanged == null ? null : () => onChanged!(!value),
    ),
  );
}

/// A [PanelSwitchRow] for a saved on/off choice.
class PanelPreferenceSwitch extends ConsumerWidget {
  const PanelPreferenceSwitch({
    super.key,
    required this.title,
    required this.provider,
    required this.onChanged,
    this.initial = true,
  });

  final String title;
  final ProviderListenable<bool?> provider;
  final ValueChanged<bool> onChanged;

  /// What an unset preference reads as.
  final bool initial;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PanelSwitchRow(
    title: title,
    value: ref.watch(provider) ?? initial,
    onChanged: onChanged,
  );
}

/// A filter that is Any, Yes or No, in the accent colour while it is on.
class PanelFilterRow extends ConsumerWidget {
  const PanelFilterRow({
    super.key,
    required this.title,
    required this.provider,
    required this.onChanged,
    this.yes,
    this.no,
  });

  final String title;
  final ProviderListenable<bool?> provider;
  final ValueChanged<bool?> onChanged;

  /// Clearer words than Yes and No, such as Unread and Read.
  final String? yes;
  final String? no;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(provider);
    return PanelSegmentRow<bool?>(
      title: title,
      options: [
        (null, context.l10n.filterStateAny),
        (true, yes ?? context.l10n.yes),
        (false, no ?? context.l10n.no),
      ],
      value: value,
      accented: value != null,
      onChanged: onChanged,
    );
  }
}

/// A name with a slider beside it, or under it where the two don't fit.
class PanelSliderRow extends StatelessWidget implements SettingsIndentedRow {
  const PanelSliderRow({
    super.key,
    this.icon,
    this.title,
    this.semanticLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.labelOf,
    required this.onChanged,
    this.onChangeEnd,
    this.onReset,
  }) : assert(title != null || semanticLabel != null);

  final IconData? icon;

  /// None where the row above already names it; [semanticLabel] is read aloud.
  final String? title;
  final String? semanticLabel;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String Function(double value) labelOf;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;

  /// Shows a button that puts the value back.
  final VoidCallback? onReset;

  static const _leastSlider = 110.0;

  @override
  double get textStart => PanelRow.textStartFor(icon);

  @override
  Widget build(BuildContext context) {
    final title = this.title;
    final valueStyle = _valueStyle(context);
    // As wide as its longest value, so the slider keeps its length.
    final valueWidth = [
      min,
      max,
      value,
    ].map((v) => _textWidth(context, labelOf(v), valueStyle)).reduce(math.max);
    final slider = Semantics(
      label: title ?? semanticLabel,
      child: Slider.adaptive(
        value: value.clamp(min, max),
        min: min,
        max: max,
        divisions: divisions,
        label: labelOf(value),
        semanticFormatterCallback: labelOf,
        activeColor: context.theme.colorScheme.primary,
        thumbColor: settingsUseIOSGroups(context) ? PanelColors.knob : null,
        onChanged: onChanged,
        onChangeEnd: onChangeEnd,
      ),
    );
    final number = SizedBox(
      width: valueWidth + 1,
      child: Text(
        labelOf(value),
        maxLines: 1,
        textAlign: TextAlign.end,
        style: valueStyle,
      ),
    );
    final reset = onReset == null
        ? null
        : IconButton(
            tooltip: context.l10n.reset,
            visualDensity: VisualDensity.compact,
            onPressed: onReset,
            icon: Icon(
              FluentIcons.arrow_clockwise_20_regular,
              size: 20,
              color: context.theme.brightAccent,
            ),
          );
    final leading = icon == null
        ? null
        : Padding(
            padding: const EdgeInsetsDirectional.only(end: _iconGap),
            child: Icon(
              icon,
              size: _iconSize,
              color: context.theme.colorScheme.onSurfaceVariant,
            ),
          );
    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: _side,
        end: reset == null ? _side : 4,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final name = title == null
              ? 0.0
              : _textWidth(context, title, _titleStyle(context)) + 12;
          final besideNumber =
              constraints.maxWidth - valueWidth - 8 - (reset == null ? 0 : 40);
          final beside =
              besideNumber - (textStart - _side) - name >= _leastSlider;
          // Large text or a narrow screen: the number goes under the slider.
          final numberBelow = besideNumber < _leastSlider;
          final end = [
            if (!numberBelow) ...[const SizedBox(width: 8), number],
            ?reset,
          ];
          return ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 46),
            child: beside
                ? Row(
                    children: [
                      ?leading,
                      if (title != null) ...[
                        Text(title, style: _titleStyle(context)),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: title == null
                            ? slider
                            : Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 220,
                                  ),
                                  child: slider,
                                ),
                              ),
                      ),
                      ...end,
                    ],
                  )
                : Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Column(
                      children: [
                        if (title != null)
                          Row(
                            children: [
                              ?leading,
                              Expanded(
                                child: Text(title, style: _titleStyle(context)),
                              ),
                            ],
                          ),
                        Row(
                          children: [
                            Expanded(child: slider),
                            ...end,
                          ],
                        ),
                        if (numberBelow)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: Text(labelOf(value), style: valueStyle),
                            ),
                          ),
                      ],
                    ),
                  ),
          );
        },
      ),
    );
  }
}

/// A count with − and +.
class PanelStepperRow extends StatelessWidget implements SettingsIndentedRow {
  const PanelStepperRow({
    super.key,
    this.icon,
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.labelOf,
    required this.onChanged,
  });

  final IconData? icon;
  final String title;
  final int value;
  final int min;
  final int max;
  final String Function(int value) labelOf;
  final ValueChanged<int> onChanged;

  @override
  double get textStart => PanelRow.textStartFor(icon);

  @override
  Widget build(BuildContext context) => PanelRow(
    icon: icon,
    title: title,
    subtitle: labelOf(value),
    enabled: true,
    onTap: null,
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: labelOf(value - 1),
          onPressed: value > min ? () => onChanged(value - 1) : null,
          icon: const Icon(FluentIcons.subtract_24_regular, size: 22),
        ),
        IconButton(
          tooltip: labelOf(value + 1),
          onPressed: value < max ? () => onChanged(value + 1) : null,
          icon: const Icon(FluentIcons.add_24_regular, size: 22),
        ),
      ],
    ),
  );
}

/// A name with its few choices in one line at the end. Long names or large
/// text put the choices under the name, and a list when even that is short.
class PanelSegmentRow<T> extends StatelessWidget {
  const PanelSegmentRow({
    super.key,
    this.title,
    required this.options,
    required this.value,
    required this.onChanged,
    this.accented = false,
  });

  final String? title;
  final List<(T value, String label)> options;
  final T value;
  final ValueChanged<T> onChanged;

  /// Fills the choice with the accent colour: a filter that is on.
  final bool accented;

  static const _padding = 10.5;
  static const _least = 34.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final title = this.title;
      final room = constraints.maxWidth - 2 * _side;
      final style = context.theme.textTheme.labelLarge?.copyWith(
        fontWeight: FontWeight.w600,
      );
      final widths = [
        for (final (_, label) in options)
          math.max(_least, _textWidth(context, label, style)) + 2 * _padding,
      ];
      final natural = widths.fold(4.0, (sum, width) => sum + width);
      final name = title == null
          ? 0.0
          : _textWidth(context, title, _titleStyle(context)) + 8;
      if (title != null && name + natural <= room) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: _side),
          child: Row(
            children: [
              Expanded(child: Text(title, style: _titleStyle(context))),
              SizedBox(width: natural, child: _segments(widths)),
            ],
          ),
        );
      }
      if (natural <= room) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(_side, 0, _side, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title == null)
                const SizedBox(height: 4)
              else
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(title, style: _titleStyle(context)),
                ),
              _segments(widths),
            ],
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(_side, 12, _side, 0),
              child: Text(title, style: _titleStyle(context)),
            ),
          for (final (option, label) in options)
            PanelRow(
              title: label,
              chosen: accented && option == value,
              trailing: option == value
                  ? Icon(
                      FluentIcons.checkmark_20_filled,
                      size: 20,
                      color: accented ? context.theme.brightAccent : null,
                    )
                  : null,
              onTap: () => onChanged(option),
            ),
        ],
      );
    },
  );

  Widget _segments(List<double> widths) => Builder(
    builder: (context) {
      final colors = PanelColors.of(context);
      return SizedBox(
        height: 46,
        child: Stack(
          children: [
            Positioned.fill(
              top: 7,
              bottom: 7,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.track,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Row(
                children: [
                  for (final (i, (option, label)) in options.indexed)
                    Expanded(
                      // Shares extra room, and keeps each label whole.
                      flex: (widths[i] * 10).round(),
                      child: _Segment(
                        label: label,
                        chosen: option == value,
                        accented: accented,
                        onTap: () => onChanged(option),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _Segment extends StatelessWidget {
  const _Segment({
    required this.label,
    required this.chosen,
    required this.accented,
    required this.onTap,
  });

  final String label;
  final bool chosen;
  final bool accented;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = PanelColors.of(context);
    final filled = chosen && accented;
    return Semantics(
      button: true,
      selected: chosen,
      inMutuallyExclusiveGroup: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      // The whole height of the row takes the tap.
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: AnimatedContainer(
            duration: context.reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 140),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: !chosen
                  ? colors.thumb.withValues(alpha: 0)
                  : filled
                  ? theme.accent
                  : colors.thumb,
              border: filled && theme.accentEdge != BorderSide.none
                  ? Border.fromBorderSide(theme.accentEdge)
                  : null,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: chosen ? FontWeight.w600 : FontWeight.w400,
                color: filled
                    ? theme.onAccent
                    : chosen
                    ? theme.colorScheme.onSurface
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A line over the choices of a menu, as high as [child]: nothing at all
/// while that is empty.
class PanelMenuHeader extends PopupMenuEntry<Never> {
  const PanelMenuHeader(this.child, {super.key});

  final Widget child;

  @override
  double get height => 0;

  @override
  bool represents(void value) => false;

  @override
  State<PanelMenuHeader> createState() => _PanelMenuHeaderState();
}

class _PanelMenuHeaderState extends State<PanelMenuHeader> {
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: widget.child,
  );
}

/// Opens [options] from the widget of [context], with the current one ticked.
Future<T?> showPanelMenu<T>(
  BuildContext context, {
  required List<(T value, String label)> options,
  required T current,
  PopupMenuEntry<T>? header,
}) {
  final box = context.findRenderObject()! as RenderBox;
  final overlay =
      Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
  return showAppleGlassMenu<T>(
    context: context,
    position: RelativeRect.fromRect(
      box.localToGlobal(Offset.zero, ancestor: overlay) & box.size,
      Offset.zero & overlay.size,
    ),
    initialValue: current,
    popUpAnimationStyle: context.motionStyle,
    constraints: BoxConstraints(maxWidth: math.max(box.size.width, 220)),
    items: [
      ?header,
      for (final (value, label) in options)
        CheckedPopupMenuItem(
          value: value,
          checked: value == current,
          child: Text(label),
        ),
    ],
  );
}

/// A row that changes its value from a menu in place.
class PanelMenuRow<T> extends StatelessWidget implements SettingsIndentedRow {
  const PanelMenuRow({
    super.key,
    this.icon,
    required this.title,
    required this.options,
    required this.value,
    required this.onChanged,
    this.valueLabel,
    this.header,
  });

  final IconData? icon;
  final String title;
  final List<(T value, String label)> options;
  final T value;
  final ValueChanged<T> onChanged;

  /// Defaults to the label of [value] in [options].
  final String? valueLabel;
  final PopupMenuEntry<T>? header;

  @override
  double get textStart => PanelRow.textStartFor(icon);

  @override
  Widget build(BuildContext context) => Builder(
    builder: (row) => PanelRow(
      icon: icon,
      title: title,
      value:
          valueLabel ??
          options.where((option) => option.$1 == value).firstOrNull?.$2 ??
          '—',
      menu: true,
      onTap: () async {
        final picked = await showPanelMenu<T>(
          row,
          options: options,
          current: value,
          header: header,
        );
        if (picked != null && picked != value) onChanged(picked);
      },
    ),
  );
}

/// The scrolling part of a panel that reaches the bottom of the screen: its
/// end fades while more follows, and its last row clears the home indicator.
class PanelScroll extends StatefulWidget {
  const PanelScroll({
    super.key,
    this.children,
    this.slivers,
    this.shrinkWrap = false,
    this.topPadding = 12,
  }) : assert((children == null) != (slivers == null));

  final List<Widget>? children;
  final List<Widget>? slivers;

  /// As high as its rows, for a panel that has no height of its own.
  final bool shrinkWrap;
  final double topPadding;

  @override
  State<PanelScroll> createState() => _PanelScrollState();
}

class _PanelScrollState extends State<PanelScroll> {
  final _more = ValueNotifier(false);

  @override
  void dispose() {
    _more.dispose();
    super.dispose();
  }

  bool _track(ScrollMetrics metrics) {
    if (metrics.axis == Axis.vertical) _more.value = metrics.extentAfter > 1;
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final surface = PanelColors.of(context).surface;
    final padding = EdgeInsets.only(
      top: widget.topPadding,
      bottom: math.max(4, MediaQuery.paddingOf(context).bottom),
    );
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) =>
          notification.depth == 0 && _track(notification.metrics),
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (notification) =>
            notification.depth == 0 && _track(notification.metrics),
        child: Stack(
          children: [
            if (widget.children case final children?)
              SingleChildScrollView(
                primary: false,
                padding: padding,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: children,
                ),
              )
            else
              CustomScrollView(
                primary: false,
                shrinkWrap: widget.shrinkWrap,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverPadding(padding: EdgeInsets.only(top: padding.top)),
                  ...widget.slivers!,
                  SliverPadding(
                    padding: EdgeInsets.only(bottom: padding.bottom),
                  ),
                ],
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 44,
              child: IgnorePointer(
                child: ValueListenableBuilder(
                  valueListenable: _more,
                  builder: (context, more, child) =>
                      more ? child! : const SizedBox.shrink(),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [surface.withValues(alpha: 0), surface],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Rows of a card that are built as they scroll into view, for lists that can
/// hold thousands.
class SliverPanelCard extends StatelessWidget {
  const SliverPanelCard({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
  });

  final int itemCount;
  final NullableIndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = PanelColors.of(context);
    final ios = settingsUseIOSGroups(context);
    final inner = settingsUseAndroidGroups ? 4.0 : 0.0;
    final card = SliverPadding(
      padding: const EdgeInsets.fromLTRB(_side, 0, _side, 12),
      sliver: SliverList.builder(
        itemCount: itemCount,
        itemBuilder: (context, index) {
          final row = Material(
            color: colors.card,
            clipBehavior: index == 0 || index == itemCount - 1 || inner > 0
                ? Clip.antiAlias
                : Clip.none,
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(index == 0 ? 20 : inner),
              bottom: Radius.circular(index == itemCount - 1 ? 20 : inner),
            ),
            child: itemBuilder(context, index),
          );
          final Widget child;
          if (index == 0) {
            child = row;
          } else if (settingsUseAndroidGroups) {
            child = Padding(padding: const EdgeInsets.only(top: 2), child: row);
          } else {
            child = Stack(
              children: [
                row,
                PositionedDirectional(
                  top: 0,
                  start: _side,
                  end: 0,
                  height: .5,
                  child: ColoredBox(color: colors.hairline),
                ),
              ],
            );
          }
          return child;
        },
      ),
    );
    if (!ios) return card;
    return Theme(
      data: theme.copyWith(
        splashFactory: NoSplash.splashFactory,
        highlightColor: theme.colorScheme.onSurface.withValues(alpha: .1),
      ),
      child: card,
    );
  }
}
