// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../../../constants/db_keys.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/mixin/shared_preferences_client_mixin.dart';
import '../../../../widgets/slider_setting_tile/slider_setting_tile.dart';

part 'reader_padding_slider.g.dart';

/// The single value used before padding was kept per viewer and orientation;
/// now only the starting point for those.
@riverpod
class ReaderPaddingKey extends _$ReaderPaddingKey
    with SharedPreferenceClientMixin<double> {
  @override
  double? build() => initialize(DBKeys.readerPadding);
}

/// Side padding as a fraction of the screen width on each side.
@riverpod
class ReaderSidePadding extends _$ReaderSidePadding
    with SharedPreferenceClientMixin<double> {
  @override
  double? build({required bool longStrip, required bool landscape}) =>
      initialize(
        switch ((longStrip, landscape)) {
          (false, false) => DBKeys.pagedPaddingPortrait,
          (false, true) => DBKeys.pagedPaddingLandscape,
          (true, false) => DBKeys.webtoonPaddingPortrait,
          (true, true) => DBKeys.webtoonPaddingLandscape,
        },
        initial:
            ref.read(readerPaddingKeyProvider) ?? DBKeys.readerPadding.initial,
      );
}

/// Side padding for one viewer in one orientation. The reader follows the
/// slider live.
class ReaderSidePaddingSlider extends ConsumerWidget {
  const ReaderSidePaddingSlider({
    super.key,
    required this.longStrip,
    required this.landscape,
    this.title,
    this.showIcon = false,
  });

  final bool longStrip;
  final bool landscape;

  /// Defaults to "Side padding".
  final String? title;
  final bool showIcon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = readerSidePaddingProvider(
      longStrip: longStrip,
      landscape: landscape,
    );
    return SliderSettingTile(
      icon: showIcon ? FluentIcons.auto_fit_width_24_regular : null,
      title: title ?? context.l10n.sidePadding,
      value: ref.watch(provider) ?? DBKeys.readerPadding.initial,
      getSliderLabel: (value) => '${(value * 100).round()}%',
      onChanged: ref.read(provider.notifier).update,
      defaultValue: DBKeys.readerPadding.initial,
      min: 0,
      max: 0.4,
      divisions: 40,
    );
  }
}
