// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../../../constants/db_keys.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/mixin/shared_preferences_client_mixin.dart';
import '../../../../../../widgets/compact_switch.dart';
import '../../../../../manga_book/data/recommendations/recommendation_repository.dart';

part 'show_recommendations_tile.g.dart';

@riverpod
class ShowRecommendations extends _$ShowRecommendations
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.showRecommendations);
}

@riverpod
class RecommendsInOverflow extends _$RecommendsInOverflow
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.recommendsInOverflow);
}

/// Recommendation provider keys the user switched off.
@riverpod
class DisabledRecommendationSources extends _$DisabledRecommendationSources
    with SharedPreferenceClientMixin<List<String>> {
  @override
  List<String>? build() => initialize(DBKeys.disabledRecommendationSources);

  void setEnabled(String key, bool enabled) => update([
    for (final k in state ?? const <String>[])
      if (k != key) k,
    if (!enabled) key,
  ]);
}

class ShowRecommendationsTile extends ConsumerWidget {
  const ShowRecommendationsTile({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return CompactSwitchListTile(
      controlAffinity: ListTileControlAffinity.trailing,
      title: Text(context.l10n.showRecommendations),
      subtitle: Text(context.l10n.showRecommendationsSubtitle),
      onChanged: ref.read(showRecommendationsProvider.notifier).update,
      value: ref.watch(showRecommendationsProvider).ifNull(true),
    );
  }
}

class RecommendsInOverflowTile extends ConsumerWidget {
  const RecommendsInOverflowTile({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(showRecommendationsProvider).ifNull(true)) {
      return const SizedBox.shrink();
    }
    return CompactSwitchListTile(
      controlAffinity: ListTileControlAffinity.trailing,
      contentPadding: const EdgeInsetsDirectional.only(start: 32, end: 16),
      title: Text(context.l10n.recommendsInOverflow),
      subtitle: Text(context.l10n.recommendsInOverflowSubtitle),
      onChanged: ref.read(recommendsInOverflowProvider.notifier).update,
      value: ref.watch(recommendsInOverflowProvider).ifNull(false),
    );
  }
}

/// One switch per recommendation source, all on until the user turns one off.
class RecommendationSourceTiles extends ConsumerWidget {
  const RecommendationSourceTiles({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(showRecommendationsProvider).ifNull(true)) {
      return const SizedBox.shrink();
    }
    final off = ref.watch(disabledRecommendationSourcesProvider) ?? const [];
    final notifier = ref.read(disabledRecommendationSourcesProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(32, 12, 16, 0),
          child: Text(
            context.l10n.recommendationSources,
            style: context.textTheme.labelLarge?.copyWith(
              color: context.theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        for (final source in recommendationSources)
          CompactSwitchListTile(
            key: ValueKey(source.key),
            controlAffinity: ListTileControlAffinity.trailing,
            contentPadding: const EdgeInsetsDirectional.only(
              start: 32,
              end: 16,
            ),
            title: Text(source.name),
            subtitle: Text(source.category),
            value: !off.contains(source.key),
            onChanged: (on) => notifier.setEnabled(source.key, on),
          ),
      ],
    );
  }
}
