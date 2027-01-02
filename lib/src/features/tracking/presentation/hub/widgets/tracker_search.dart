// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../constants/app_sizes.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/hooks/debounced_hook.dart';
import '../../../../../utils/misc/toast/toast.dart';
import '../../../../../widgets/app_bottom_sheet.dart';
import '../../../../../widgets/search_field.dart';
import '../../../controller/manga_track_records_controller.dart';
import '../../../controller/tracker_search_controller.dart';
import '../../../data/graphql/__generated__/query.graphql.dart';
import '../../../data/tracker_repository.dart';

class TrackerSearch extends HookConsumerWidget {
  const TrackerSearch({
    super.key,
    required this.mangaId,
    required this.mangaTitle,
    required this.tracker,
    required this.title,
    required this.onBound,
  });

  final int mangaId;
  final String mangaTitle;
  final Fragment$TrackerDto tracker;
  final String title;
  final VoidCallback onBound;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rawInput = useState(mangaTitle);
    // Debounce to avoid AniList/MAL rate limits (429).
    final query = useSettled(rawInput.value, const Duration(milliseconds: 400));
    final selected = useState<Fragment$TrackSearchDto?>(null);
    // The tracker answers in a few seconds: the button shows it is working.
    final binding = useState(false);
    // Block binding until results match the typed query.
    final searchPending = rawInput.value != query;

    void onInput(String? value) {
      rawInput.value = value ?? '';
      // Clear the old selection so a new query cannot bind a stale result.
      selected.value = null;
    }

    final resultsAsync = query.isEmpty
        ? null
        : ref.watch(searchTrackerProvider(trackerId: tracker.id, query: query));

    Future<void> bind({required bool private}) async {
      final entry = selected.value;
      if (entry == null || binding.value) return;
      binding.value = true;
      final result = await AsyncValue.guard(
        () => ref
            .read(trackerRepositoryProvider)
            .bind(
              mangaId: mangaId,
              trackerId: tracker.id,
              remoteId: entry.remoteId,
              private: private,
            ),
      );
      // Both branches use ref; the sheet may have been dismissed during binding.
      if (!context.mounted) return;
      binding.value = false;
      if (result.hasError) {
        result.showToastOnError(ref.read(toastProvider));
        return;
      }
      ref.invalidate(mangaTrackRecordsProvider(mangaId: mangaId));
      ref
          .read(toastProvider)
          ?.show(context.l10n.trackBindSuccess(tracker.name));
      onBound();
      // Done: back to the Tracking sheet, which now shows the new record.
      Navigator.of(context).pop();
    }

    // Full height, like a page sliding up: room for the results under the
    // keyboard and the same height whatever the results are.
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        children: [
          AppSheetHeader(title: title),

          SizedBox(
            width: context.windowSizeClass >= WindowSizeClass.expanded
                ? context.widthScale(scale: .5)
                : null,
            child: Padding(
              padding: KEdgeInsets.h16v4.size,
              child: SearchField(
                initialText: mangaTitle,
                hintText: context.l10n.search,
                autofocus: false,
                onSubmitted: onInput,
                onChanged: onInput,
              ),
            ),
          ),

          if (!searchPending && selected.value != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: OverflowBar(
                spacing: 8,
                overflowSpacing: 4,
                children: [
                  FilledButton(
                    onPressed: binding.value
                        ? null
                        : () => bind(private: false),
                    child: binding.value
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(context.l10n.track),
                  ),
                  if (tracker.supportsPrivateTracking)
                    OutlinedButton(
                      onPressed: binding.value
                          ? null
                          : () => bind(private: true),
                      child: Text(context.l10n.trackPrivately),
                    ),
                ],
              ),
            ),

          Expanded(
            child: query.isEmpty
                ? const SizedBox.shrink()
                : searchPending
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: CircularProgressIndicator(),
                    ),
                  )
                : resultsAsync!.showUiWhenData(
                    context,
                    (results) {
                      if (results.isEmpty) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(context.l10n.noSearchResults),
                          ),
                        );
                      }
                      return ListView.builder(
                        itemCount: results.length,
                        itemBuilder: (context, index) {
                          final result = results[index];
                          final isSelected =
                              selected.value?.remoteId == result.remoteId;
                          return _TrackSearchResultTile(
                            result: result,
                            isSelected: isSelected,
                            onTap: () {
                              selected.value = isSelected ? null : result;
                            },
                          );
                        },
                      );
                    },
                    refresh: () => ref.invalidate(
                      searchTrackerProvider(
                        trackerId: tracker.id,
                        query: query,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _TrackSearchResultTile extends StatelessWidget {
  const _TrackSearchResultTile({
    required this.result,
    required this.isSelected,
    required this.onTap,
  });

  final Fragment$TrackSearchDto result;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        color: isSelected
            ? context.theme.colorScheme.primaryContainer.withValues(alpha: 0.3)
            : null,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Image.network(
                result.coverUrl,
                width: 56,
                height: 80,
                fit: BoxFit.cover,
                cacheWidth: (56 * MediaQuery.devicePixelRatioOf(context))
                    .round(),
                errorBuilder: (_, _, _) => Container(
                  width: 56,
                  height: 80,
                  color: context.theme.colorScheme.surfaceContainerHighest,
                  child: const Icon(FluentIcons.image_off_24_regular),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    result.title,
                    style: context.textTheme.titleSmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [
                      result.publishingType,
                      result.publishingStatus,
                    ].where((part) => part.isNotEmpty).join(' · '),
                    style: context.textTheme.bodySmall?.copyWith(
                      color: context.theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (result.summary.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      result.summary,
                      style: context.textTheme.bodySmall,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
            if (isSelected)
              Icon(
                FluentIcons.checkmark_circle_24_filled,
                color: context.theme.colorScheme.primary,
              ),
          ],
        ),
      ),
    );
  }
}
