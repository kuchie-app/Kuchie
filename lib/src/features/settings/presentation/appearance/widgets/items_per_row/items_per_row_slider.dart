// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../library/presentation/library/controller/library_controller.dart';
import '../../../../widgets/slider_setting_tile/slider_setting_tile.dart';

/// Library covers per row for one orientation, the same setting as the
/// library's display sheet. Auto fits as many as the cover size allows.
class ItemsPerRowSlider extends ConsumerWidget {
  const ItemsPerRowSlider({super.key, required this.landscape});

  final bool landscape;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final columns =
        (landscape
            ? ref.watch(libraryLandscapeColumnsProvider)
            : ref.watch(libraryPortraitColumnsProvider)) ??
        0;
    final auto = context.l10n.itemsPerRowAuto;
    return SliderSettingTile(
      title: landscape
          ? context.l10n.itemsPerRowLandscape
          : context.l10n.itemsPerRowPortrait,
      value: columns.toDouble(),
      defaultValue: 0,
      min: 0,
      max: 10,
      divisions: 10,
      getSliderLabel: (value) => value == 0 ? auto : '${value.round()}',
      onChanged: (value) => landscape
          ? ref
                .read(libraryLandscapeColumnsProvider.notifier)
                .update(value.round())
          : ref
                .read(libraryPortraitColumnsProvider.notifier)
                .update(value.round()),
    );
  }
}
