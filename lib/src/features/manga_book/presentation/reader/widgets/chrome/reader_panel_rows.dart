// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/db_keys.dart';
import '../../../../../../constants/enum.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/theme/brand.dart';
import '../../../../../../widgets/panel/panel_rows.dart';
import '../../../../../../widgets/panel/panel_theme.dart';
import '../../../../../settings/presentation/reader/widgets/reader_padding_slider/reader_padding_slider.dart';
import '../../../../../settings/widgets/settings_group_card/settings_group_card.dart';

/// The colour around the page, picked from the colours themselves.
class ReaderBackgroundRow extends StatelessWidget
    implements SettingsIndentedRow {
  const ReaderBackgroundRow({
    super.key,
    this.icon,
    required this.value,
    required this.onChanged,
  });

  final IconData? icon;
  final ReaderBackgroundColor value;
  final ValueChanged<ReaderBackgroundColor> onChanged;

  /// Not the order they are stored in.
  static const _order = [
    ReaderBackgroundColor.black,
    ReaderBackgroundColor.gray,
    ReaderBackgroundColor.white,
    ReaderBackgroundColor.automatic,
  ];

  @override
  double get textStart => PanelRow.textStartFor(icon);

  @override
  Widget build(BuildContext context) => PanelRow(
    icon: icon,
    title: context.l10n.readerBackgroundColor,
    enabled: true,
    onTap: null,
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final color in _order)
          _Swatch(
            color: color,
            chosen: color == value,
            onTap: () => onChanged(color),
          ),
      ],
    ),
  );
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.color,
    required this.chosen,
    required this.onTap,
  });

  final ReaderBackgroundColor color;
  final bool chosen;
  final VoidCallback onTap;

  /// Lighter than the page's own grey, which is hard to tell from black on a
  /// dark panel.
  static const _gray = Color(0xFF7A7A80);

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Semantics(
      button: true,
      selected: chosen,
      inMutuallyExclusiveGroup: true,
      label: color.toLocale(context),
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 34,
          height: 44,
          child: Center(
            child: Container(
              width: 30,
              height: 30,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  width: 2,
                  color: theme.brightAccent.withValues(alpha: chosen ? 1 : 0),
                ),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: PanelColors.of(
                      context,
                    ).hairline.withValues(alpha: .3),
                  ),
                  color: switch (color) {
                    ReaderBackgroundColor.black => Colors.black,
                    ReaderBackgroundColor.gray => _gray,
                    ReaderBackgroundColor.white => Colors.white,
                    ReaderBackgroundColor.automatic => null,
                  },
                  gradient: color == ReaderBackgroundColor.automatic
                      ? const LinearGradient(
                          colors: [
                            Colors.black,
                            Colors.black,
                            Colors.white,
                            Colors.white,
                          ],
                          stops: [0, .5, .5, 1],
                        )
                      : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Side padding of the viewer on screen, for the way the phone is held.
class ReaderSidePaddingRow extends ConsumerWidget
    implements SettingsIndentedRow {
  const ReaderSidePaddingRow({
    super.key,
    this.icon,
    this.titled = true,
    required this.longStrip,
    required this.landscape,
  });

  final IconData? icon;

  /// Off where the panel itself is called Side padding.
  final bool titled;
  final bool longStrip;
  final bool landscape;

  @override
  double get textStart => PanelRow.textStartFor(icon);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = readerSidePaddingProvider(
      longStrip: longStrip,
      landscape: landscape,
    );
    final notifier = ref.read(provider.notifier);
    return PanelSliderRow(
      icon: icon,
      title: titled ? context.l10n.sidePadding : null,
      semanticLabel: context.l10n.sidePadding,
      value: ref.watch(provider) ?? DBKeys.readerPadding.initial,
      min: 0,
      max: .4,
      divisions: 40,
      labelOf: (value) => '${(value * 100).round()}%',
      onChanged: notifier.update,
      onReset: () => notifier.update(DBKeys.readerPadding.initial),
    );
  }
}
