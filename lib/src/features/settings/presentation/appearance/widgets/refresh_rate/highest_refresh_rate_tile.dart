// Copyright (c) 2026 Contributors to the Suwayomi project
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
import '../../../../../../utils/platform/refresh_rate.dart';
import '../../../../../../widgets/compact_switch.dart';
import '../../../../../../widgets/ios/ios_settings_group_scope.dart';
import '../../../../../local_collection/presentation/local_ui.dart';

part 'highest_refresh_rate_tile.g.dart';

@riverpod
class HighestRefreshRate extends _$HighestRefreshRate
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.highestRefreshRate);
}

/// Keeps an Android screen at its fastest. Some makers hold apps at 60 Hz
/// until they ask for more. iPhone has no such row: there Flutter always asks
/// for all the screen can do.
class HighestRefreshRateTile extends ConsumerWidget {
  const HighestRefreshRateTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rate = androidTopRefreshRate.round();
    return CompactSwitchListTile(
      secondary: settingsLeading(
        context,
        const Icon(FluentIcons.top_speed_24_regular),
      ),
      controlAffinity: ListTileControlAffinity.trailing,
      title: Text(
        localText(context, 'Highest refresh rate', 'Laju layar tertinggi'),
      ),
      subtitle: Text(
        localText(
          context,
          'Up to $rate Hz. Uses more battery.',
          'Hingga $rate Hz. Lebih boros baterai.',
        ),
      ),
      value: ref.watch(highestRefreshRateProvider).ifNull(),
      // kuchie_app.dart passes it on to Android.
      onChanged: ref.read(highestRefreshRateProvider.notifier).update,
    );
  }
}
