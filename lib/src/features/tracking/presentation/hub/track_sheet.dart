// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:collection/collection.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../routes/router_config.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/misc/readable_error.dart';
import '../../../../widgets/app_bottom_sheet.dart';
import '../../../manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import '../../../manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import '../../../settings/widgets/settings_group_card/settings_group_card.dart';
import '../../controller/manga_track_records_controller.dart';
import '../../data/graphql/__generated__/query.graphql.dart';
import '../../data/tracker_repository.dart';
import '../tracker_ahead_prompt.dart';
import '../tracker_icon.dart';
import 'widgets/track_editor.dart';
import 'widgets/tracker_search.dart';

Future<void> showTrackSheet(
  BuildContext context,
  int mangaId, {
  String mangaTitle = '',
}) async {
  // Signed in to no tracker and nothing bound: the Tracking settings, where
  // the trackers sign in, instead of an empty sheet.
  final container = ProviderScope.containerOf(context, listen: false);
  // Progress may have moved since the records were last read (reading, a
  // change on the tracker's site): the sheet asks again each time it opens.
  container.invalidate(mangaTrackRecordsProvider(mangaId: mangaId));
  final trackers = await AsyncValue.guard(
    () => container.read(trackersProvider.future),
  );
  // Records are asked for only then, so a signed-in sheet opens at once.
  if (trackers.value?.any((t) => t.isLoggedIn) == false) {
    final records = await AsyncValue.guard(
      () => container.read(mangaTrackRecordsProvider(mangaId: mangaId).future),
    );
    if (!context.mounted) return;
    if (records.value?.isEmpty ?? false) {
      await const TrackingSettingsRoute().push<void>(context);
      return;
    }
  }
  if (!context.mounted) return;
  // The series page's Tracking button follows what is bound or removed here
  // right away, instead of after the page is opened again.
  final page = mangaWithIdProvider(mangaId: mangaId);
  final follow = container.listen(mangaTrackRecordsProvider(mangaId: mangaId), (
    _,
    next,
  ) {
    final records = next.value;
    if (records == null) return;
    // This runs while Riverpod rebuilds providers; changing the series then
    // can rebuild its readers twice in one frame, which stops the scheduler.
    // Right after the rebuild it starts a frame of its own.
    scheduleMicrotask(() {
      if (!container.read(page.exists)) return;
      container.read(page.notifier).showTrackRecords([
        for (final record in records)
          Fragment$MangaDto$trackRecords$nodes(
            id: record.id,
            trackerId: record.trackerId,
            remoteId: record.remoteId,
            status: record.status,
            score: record.score,
            title: record.title,
          ),
      ]);
    });
  });
  try {
    await showAppBottomSheet<void>(
      context: context,
      builder: (_) =>
          TrackSheetContent(mangaId: mangaId, mangaTitle: mangaTitle),
    );
  } finally {
    follow.close();
  }
}

class TrackSheetContent extends ConsumerWidget {
  const TrackSheetContent({
    super.key,
    required this.mangaId,
    this.mangaTitle = '',
  });

  final int mangaId;
  final String mangaTitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSheetHeader(
          title: context.l10n.tracking,
          trailing: TrackRoundButton(
            icon: FluentIcons.settings_24_regular,
            tooltip: context.l10n.manageTrackers,
            size: 44,
            onPressed: () {
              Navigator.of(context).pop();
              const TrackingSettingsRoute().push(context);
            },
          ),
        ),
        Flexible(child: _buildBody(context, ref)),
      ],
    );
  }

  Widget _buildBody(BuildContext context, WidgetRef ref) {
    final trackersAsync = ref.watch(trackersProvider);
    final recordsAsync = ref.watch(mangaTrackRecordsProvider(mangaId: mangaId));

    if (trackersAsync.hasError || recordsAsync.hasError) {
      return _ErrorState(
        message: readableError(
          context,
          trackersAsync.error ?? recordsAsync.error,
        ),
        onRetry: () {
          ref.invalidate(trackersProvider);
          ref.invalidate(mangaTrackRecordsProvider(mangaId: mangaId));
        },
      );
    }

    // Keep existing content visible during reloads; only initial loading needs a spinner.
    if (!trackersAsync.hasValue || !recordsAsync.hasValue) {
      return const SizedBox(
        height: 200,
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final trackers = trackersAsync.value ?? [];
    final records = recordsAsync.value ?? [];
    final loggedIn = trackers.where((t) => t.isLoggedIn).toList();
    final loggedOutBound = trackers
        .where((t) => !t.isLoggedIn)
        .where((t) => records.any((r) => r.trackerId == t.id))
        .toList();

    final bound = [
      for (final tracker in loggedIn)
        if (records.firstWhereOrNull((r) => r.trackerId == tracker.id)
            case final record?)
          (tracker, record),
    ];
    final unbound = [
      for (final tracker in loggedIn)
        if (!records.any((r) => r.trackerId == tracker.id)) tracker,
    ];

    if (loggedIn.isEmpty && loggedOutBound.isEmpty) {
      return const SingleChildScrollView(child: _EmptyLoginState());
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // What is tracked first, each tracker one card.
          for (final (tracker, record) in bound) ...[
            TrackEditor(
              key: ValueKey(record.id),
              tracker: tracker,
              trackRecord: record,
              mangaId: mangaId,
            ),
            const SizedBox(height: 14),
          ],
          for (final tracker in loggedOutBound) ...[
            _LoggedOutBoundCard(
              tracker: tracker,
              record: records.firstWhere((r) => r.trackerId == tracker.id),
            ),
            const SizedBox(height: 14),
          ],
          if (unbound.isNotEmpty) ...[
            SettingsGroupHeading(
              label: context.l10n.addTracking,
              first: bound.isEmpty && loggedOutBound.isEmpty,
            ),
            SettingsGroupCard(
              children: [
                for (final tracker in unbound)
                  _AddTrackerRow(
                    tracker: tracker,
                    mangaId: mangaId,
                    mangaTitle: mangaTitle,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _EmptyLoginState extends StatelessWidget {
  const _EmptyLoginState();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(FluentIcons.arrow_sync_dismiss_24_regular, size: 48),
          const SizedBox(height: 12),
          Text(
            context.l10n.noTrackersLoggedIn,
            style: context.textTheme.bodyLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          FilledButton.tonal(
            onPressed: () {
              Navigator.of(context).pop();
              const TrackingSettingsRoute().push(context);
            },
            child: Text(context.l10n.manageTrackers),
          ),
        ],
      ),
    );
  }
}

/// A signed-in tracker this series is not on yet: its logo and name, and a
/// tap that searches it.
class _AddTrackerRow extends ConsumerWidget {
  const _AddTrackerRow({
    required this.tracker,
    required this.mangaId,
    required this.mangaTitle,
  });

  final Fragment$TrackerDto tracker;
  final int mangaId;
  final String mangaTitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Semantics(
    button: true,
    label: '${context.l10n.addTracking}: ${tracker.name}',
    excludeSemantics: true,
    child: SettingsImageRow(
      image: TrackerIcon(tracker.icon, size: SettingsImageRow.imageSize),
      title: tracker.name,
      trailing: Icon(
        FluentIcons.add_circle_24_regular,
        color: context.theme.colorScheme.primary,
      ),
      onTap: () => showAppBottomSheet<void>(
        context: context,
        builder: (_) => TrackerSearch(
          mangaId: mangaId,
          mangaTitle: mangaTitle,
          tracker: tracker,
          title: context.l10n.addTracking,
          onBound: () {
            ref.invalidate(mangaTrackRecordsProvider(mangaId: mangaId));
            // Binding reads the tracker's entry, which may be further than
            // this library.
            if (context.mounted) {
              offerTrackerProgress(context, ref, mangaId, always: true);
            }
          },
        ),
      ),
    ),
  );
}

class _LoggedOutBoundCard extends StatelessWidget {
  const _LoggedOutBoundCard({required this.tracker, required this.record});

  final Fragment$TrackerDto tracker;
  final Fragment$TrackRecordDto record;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colorScheme;
    return TrackCardFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TrackCardHeader(tracker: tracker, title: record.title),
          const SizedBox(height: 14),
          Material(
            color: colors.primary.withValues(alpha: .14),
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () {
                Navigator.of(context).pop();
                const TrackingSettingsRoute().push(context);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  context.l10n.logInToEdit,
                  textAlign: TextAlign.center,
                  style: context.textTheme.labelLarge?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          TextButton(onPressed: onRetry, child: Text(context.l10n.refresh)),
        ],
      ),
    );
  }
}
