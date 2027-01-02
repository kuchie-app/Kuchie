// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoSlidingSegmentedControl;
import 'package:material_ui/material_ui.dart';

import '../../../../../routes/navigation.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../widgets/compact_switch.dart';
import '../../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../../../widgets/ios/ios_settings_group_scope.dart';
import '../../../../security/security_settings_screen.dart';
import '../../../widgets/settings_group_card/settings_group_card.dart';

class ReaderBoolTile extends StatelessWidget {
  const ReaderBoolTile({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.indent = false,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool indent;

  @override
  Widget build(BuildContext context) {
    return CompactSwitchListTile(
      controlAffinity: ListTileControlAffinity.trailing,
      contentPadding: indent
          ? const EdgeInsetsDirectional.only(start: 32, end: 16)
          : null,
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle!),
      value: value,
      onChanged: onChanged,
    );
  }
}

class ReaderChoiceChips<T> extends StatelessWidget {
  const ReaderChoiceChips({
    super.key,
    required this.label,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onSelected,
  });

  final String label;
  final List<T> values;
  final T selected;
  final String Function(T) labelOf;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    // iOS Settings: a row with the choice at its end, which opens a list
    // of the choices with a check, as Reading mode does.
    if (IOSSettingsGroupScope.of(context)) {
      return SettingsChoiceTile(
        title: label,
        value: labelOf(selected),
        onTap: () => Navigator.of(context).push(
          AppPageRoute<void>(
            builder: (page) => SettingsListPage(
              title: label,
              children: [
                SettingsGroupCard(
                  children: [
                    for (final v in values)
                      SettingsCheckRow(
                        title: labelOf(v),
                        selected: v == selected,
                        onTap: () {
                          onSelected(v);
                          Navigator.of(page).pop();
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              label,
              style:
                  context.theme.listTileTheme.titleTextStyle ??
                  context.textTheme.titleMedium?.copyWith(
                    color: context.theme.colorScheme.onSurface,
                  ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final v in values)
                FilterChip(
                  selected: v == selected,
                  showCheckmark: false,
                  label: Text(labelOf(v)),
                  onSelected: (_) => onSelected(v),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class ReaderIntSliderTile extends StatelessWidget {
  const ReaderIntSliderTile({
    super.key,
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.labelOf,
    required this.onChanged,
  });

  final String title;
  final int value;
  final int min;
  final int max;
  final String Function(int) labelOf;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: Text(title),
      subtitle: Row(
        children: [
          Expanded(
            child: Slider(
              value: value.toDouble(),
              min: min.toDouble(),
              max: max.toDouble(),
              divisions: max - min,
              label: labelOf(value),
              onChanged: (v) => onChanged(v.round()),
            ),
          ),
          Text(labelOf(value)),
        ],
      ),
    );
  }
}

/// Switches a settings page between a few versions of the same controls.
class ReaderSettingSegments<T> extends StatelessWidget {
  const ReaderSettingSegments({
    super.key,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onSelected,
  });

  final List<T> values;
  final T selected;
  final String Function(T) labelOf;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) => Padding(
    padding: settingsUseIOSGroups(context)
        ? EdgeInsets.fromLTRB(16, 4, 16, 16).onDesktopPageLine(context)
        : EdgeInsets.fromLTRB(12, 0, 12, 16).onDesktopPageLine(context),
    child: SizedBox(
      width: double.infinity,
      // iOS: the system's own segmented control, as in iOS Settings.
      child: settingsUseIOSGroups(context)
          ? CupertinoSlidingSegmentedControl<int>(
              groupValue: values.indexOf(selected),
              // As iOS: in light mode a light grey track and a white thumb
              // (the track was white like the cards, the thumb darker); in
              // dark a dark track and a lighter grey thumb.
              backgroundColor: context.theme.brightness == Brightness.light
                  ? context.colorScheme.onSurface.withValues(alpha: .07)
                  : context.colorScheme.surfaceContainerHigh,
              thumbColor: context.theme.brightness == Brightness.light
                  ? context.colorScheme.surfaceContainerLowest
                  : Color.alphaBlend(
                      context.colorScheme.onSurface.withValues(alpha: .24),
                      context.colorScheme.surfaceContainerHigh,
                    ),
              children: {
                for (var i = 0; i < values.length; i++)
                  i: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                      labelOf(values[i]),
                      style: TextStyle(color: context.colorScheme.onSurface),
                    ),
                  ),
              },
              onValueChanged: (i) {
                if (i != null) onSelected(values[i]);
              },
            )
          : SegmentedButton<T>(
              showSelectedIcon: false,
              segments: [
                for (final value in values)
                  ButtonSegment(value: value, label: Text(labelOf(value))),
              ],
              selected: {selected},
              onSelectionChanged: (picked) => onSelected(picked.single),
            ),
    ),
  );
}
