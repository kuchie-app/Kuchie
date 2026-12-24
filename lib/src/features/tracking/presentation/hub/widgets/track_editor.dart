// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:math' as math;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/shown_names.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/launch_url_in_web.dart';
import '../../../../../utils/misc/app_utils.dart';
import '../../../../../utils/misc/toast/toast.dart';
import '../../../../../utils/motion/reduce_motion.dart';
import '../../../../../widgets/app_bottom_sheet.dart';
import '../../../../../widgets/ios/apple_glass_popover.dart';
import '../../../../../widgets/popup_widgets/app_dialog.dart';
import '../../../../manga_book/presentation/manga_details/controller/series_chapters.dart';
import '../../../../manga_book/presentation/manga_details/widgets/chapter_context_menu.dart';
import '../../../../settings/widgets/settings_group_card/settings_group_card.dart';
import '../../../controller/manga_track_records_controller.dart';
import '../../../data/graphql/__generated__/query.graphql.dart';
import '../../../data/tracker_repository.dart';
import '../../../domain/tracker_ahead.dart';
import '../../tracker_ahead_prompt.dart';
import '../../tracker_icon.dart';
import 'tracker_search.dart';

/// How long − and + wait for the next tap before the tracker hears of it:
/// five quick taps make one request, with the number already shown.
const trackChapterSettle = Duration(milliseconds: 600);

/// A card as wide as the sheet's groups, rounded like them on iOS.
class TrackCardFrame extends StatelessWidget {
  const TrackCardFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ios = settingsUseIOSGroups(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: ios ? 16 : 12),
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: ios
            ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(26))
            : null,
        child: Padding(padding: const EdgeInsets.all(16), child: child),
      ),
    );
  }
}

/// The tracker's logo, its name and the entry it is bound to.
class TrackCardHeader extends StatelessWidget {
  const TrackCardHeader({
    super.key,
    required this.tracker,
    required this.title,
    this.private = false,
    this.trailing,
  });

  final Fragment$TrackerDto tracker;
  final String title;
  final bool private;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colorScheme;
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: TrackerIcon(tracker.icon, size: 40),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      tracker.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (private) ...[
                    const SizedBox(width: 6),
                    Icon(
                      FluentIcons.lock_closed_16_regular,
                      size: 14,
                      color: colors.onSurfaceVariant,
                      semanticLabel: context.l10n.trackPrivateBadge,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 2),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// A round grey button, as the sheet's close button.
class TrackRoundButton extends StatelessWidget {
  const TrackRoundButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 40,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    icon: Icon(icon, size: 20),
    onPressed: onPressed,
    style: IconButton.styleFrom(
      minimumSize: Size.square(size),
      fixedSize: Size.square(size),
      padding: EdgeInsets.zero,
      backgroundColor: context.theme.colorScheme.onSurface.withValues(
        alpha: .08,
      ),
    ),
  );
}

/// One bound tracker: chapter with − and +, a nudge when Kuchie has read
/// further, then status, score and dates as tiles. Each tile changes in
/// place; the "…" menu holds the rest.
class TrackEditor extends HookConsumerWidget {
  const TrackEditor({
    super.key,
    required this.tracker,
    required this.trackRecord,
    required this.mangaId,
  });

  final Fragment$TrackerDto tracker;
  final Fragment$TrackRecordDto trackRecord;
  final int mangaId;

  Future<void> _doUpdate(
    WidgetRef ref,
    BuildContext context,
    Future<void> Function() mutation,
  ) async {
    final result = await AsyncValue.guard(mutation);
    // Both branches use ref; the sheet may have been dismissed during the mutation.
    if (!context.mounted) return;
    if (result.hasError) {
      result.showToastOnError(ref.read(toastProvider));
    }
    ref.invalidate(mangaTrackRecordsProvider(mangaId: mangaId));
  }

  /// Server epoch milliseconds; "0" means unset.
  static DateTime? _epochToDate(String epochMs) {
    if (epochMs == '0' || epochMs.isEmpty) return null;
    final ms = int.tryParse(epochMs);
    if (ms == null || ms == 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }

  /// Stores local midnight as epoch milliseconds.
  static String _dateToEpoch(DateTime dt) =>
      DateTime(dt.year, dt.month, dt.day).millisecondsSinceEpoch.toString();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(trackerRepositoryProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final colors = context.theme.colorScheme;

    // − and + show at once and reach the tracker once the taps settle.
    final pending = useState<double?>(null);
    final timer = useRef<Timer?>(null);
    final unsent = useRef<double?>(null);
    useEffect(
      () => () {
        timer.value?.cancel();
        final chapter = unsent.value;
        if (chapter == null) return;
        // Closed before the taps settled: still sent, without the sheet.
        unawaited(
          AppUtils.guard(
            () =>
                repo.update(recordId: trackRecord.id, lastChapterRead: chapter),
            container.read(toastProvider),
          ).whenComplete(
            () => container.invalidate(
              mangaTrackRecordsProvider(mangaId: mangaId),
            ),
          ),
        );
      },
      [trackRecord.id],
    );
    final shown = pending.value ?? trackRecord.lastChapterRead;

    void send(double chapter, {Duration wait = trackChapterSettle}) {
      pending.value = chapter;
      unsent.value = chapter;
      timer.value?.cancel();
      timer.value = Timer(wait, () async {
        unsent.value = null;
        final result = await AsyncValue.guard(
          () => repo.update(recordId: trackRecord.id, lastChapterRead: chapter),
        );
        if (!context.mounted) return;
        result.showToastOnError(ref.read(toastProvider));
        // The number stays until the record read back replaces it, so it
        // never flicks back to the old one; a failure shows the tracker's.
        await AsyncValue.guard(
          () => ref.refresh(mangaTrackRecordsProvider(mangaId: mangaId).future),
        );
        if (context.mounted && unsent.value == null) pending.value = null;
      });
    }

    final chapters = ref
        .watch(
          seriesChaptersProvider(chapterListOf(mangaId, everyScanlator: true)),
        )
        .chapters
        .value;
    // Trackers count whole chapters.
    final readHere = chapterReadHere(chapters ?? const []).floorToDouble();

    String? statusTitle;
    for (final status in tracker.statuses) {
      if (status.value == trackRecord.status) {
        statusTitle = trackStatusName(context.l10n, status.name);
      }
    }
    final score = trackRecord.displayScore;
    final start = _epochToDate(trackRecord.startDate);
    final finish = _epochToDate(trackRecord.finishDate);

    return TrackCardFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TrackCardHeader(
            tracker: tracker,
            title: trackRecord.title,
            private: trackRecord.private,
            trailing: Builder(
              builder: (button) => TrackRoundButton(
                icon: FluentIcons.more_horizontal_24_regular,
                tooltip: MaterialLocalizations.of(context).showMenuTooltip,
                onPressed: () => _openMenu(button, ref, repo),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Semantics(
                  button: true,
                  label: context.l10n.trackChaptersRead,
                  value: _chapterText(shown, trackRecord.totalChapters),
                  excludeSemantics: true,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () async {
                      final typed = await _editChapters(
                        context,
                        shown,
                        trackRecord.totalChapters,
                      );
                      if (typed != null && typed != shown) {
                        send(typed, wait: Duration.zero);
                      }
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.l10n.trackChaptersRead,
                          style: context.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: trackerChapterLabel(shown),
                                style: context.textTheme.headlineMedium
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              if (trackRecord.totalChapters > 0)
                                TextSpan(
                                  text: '  / ${trackRecord.totalChapters}',
                                  style: context.textTheme.bodyLarge?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              TrackRoundButton(
                icon: FluentIcons.subtract_24_regular,
                tooltip: '−1',
                onPressed: shown <= 0
                    ? null
                    : () => send(math.max(0, shown.ceilToDouble() - 1)),
              ),
              const SizedBox(width: 8),
              TrackRoundButton(
                icon: FluentIcons.add_24_regular,
                tooltip: '+1',
                onPressed: () => send(shown.floorToDouble() + 1),
              ),
            ],
          ),
          if (readHere > shown) ...[
            const SizedBox(height: 10),
            _ReadFurther(
              chapter: trackerChapterLabel(readHere),
              onUpdate: () => send(readHere, wait: Duration.zero),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _Tile(
                  label: context.l10n.trackStatus,
                  value: statusTitle ?? '—',
                  menu: true,
                  onTap: tracker.statuses.isEmpty
                      ? null
                      : (tile) async {
                          final picked = await _pick(tile, [
                            for (final status in tracker.statuses)
                              (
                                value: status.value,
                                title: trackStatusName(
                                  context.l10n,
                                  status.name,
                                ),
                              ),
                          ], trackRecord.status);
                          if (picked == null || !context.mounted) return;
                          await _doUpdate(
                            ref,
                            context,
                            () => repo.update(
                              recordId: trackRecord.id,
                              status: picked,
                            ),
                          );
                        },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _Tile(
                  label: context.l10n.trackScore,
                  value: score.isEmpty ? '—' : score,
                  menu: true,
                  onTap: tracker.scores.isEmpty
                      ? null
                      : (tile) async {
                          final picked = await _pick(tile, [
                            for (final option in tracker.scores)
                              (value: option, title: option),
                          ], score);
                          if (picked == null || !context.mounted) return;
                          await _doUpdate(
                            ref,
                            context,
                            () => repo.update(
                              recordId: trackRecord.id,
                              scoreString: picked,
                            ),
                          );
                        },
                ),
              ),
            ],
          ),
          if (tracker.supportsReadingDates) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                for (final (index, (label, date, isStart)) in [
                  (context.l10n.trackStartDate, start, true),
                  (context.l10n.trackFinishDate, finish, false),
                ].indexed) ...[
                  if (index > 0) const SizedBox(width: 8),
                  Expanded(
                    child: _Tile(
                      label: label,
                      value: date == null ? '—' : date.toDateString,
                      onTap: (_) async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: date ?? DateTime.now(),
                          firstDate: DateTime(1900),
                          lastDate: DateTime(2100),
                          switchToInputEntryModeIcon: const Icon(
                            FluentIcons.edit_24_regular,
                          ),
                          switchToCalendarEntryModeIcon: const Icon(
                            FluentIcons.calendar_24_regular,
                          ),
                        );
                        if (picked == null || !context.mounted) return;
                        await _doUpdate(
                          ref,
                          context,
                          () => repo.update(
                            recordId: trackRecord.id,
                            startDate: isStart ? _dateToEpoch(picked) : null,
                            finishDate: isStart ? null : _dateToEpoch(picked),
                          ),
                        );
                      },
                      onClear: date == null
                          ? null
                          : () => _doUpdate(
                              ref,
                              context,
                              () => repo.update(
                                recordId: trackRecord.id,
                                startDate: isStart ? '0' : null,
                                finishDate: isStart ? null : '0',
                              ),
                            ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  static String _chapterText(double chapter, int total) => total > 0
      ? '${trackerChapterLabel(chapter)} / $total'
      : trackerChapterLabel(chapter);

  Future<void> _openMenu(
    BuildContext button,
    WidgetRef ref,
    TrackerRepository repo,
  ) async {
    final l10n = button.l10n;
    final action = await showAppleGlassMenu<_MenuAction>(
      context: button,
      position: _anchor(button),
      popUpAnimationStyle: button.motionStyle,
      items: [
        if (trackRecord.remoteUrl.isNotEmpty)
          PopupMenuItem(
            value: _MenuAction.open,
            child: ChapterMenuRow(
              icon: FluentIcons.open_24_regular,
              label: l10n.openInBrowser,
            ),
          ),
        PopupMenuItem(
          value: _MenuAction.refresh,
          child: ChapterMenuRow(
            icon: FluentIcons.arrow_clockwise_24_regular,
            label: l10n.refresh,
          ),
        ),
        PopupMenuItem(
          value: _MenuAction.changeEntry,
          child: ChapterMenuRow(
            icon: FluentIcons.edit_24_regular,
            label: l10n.trackChangeEntry,
          ),
        ),
        if (tracker.supportsPrivateTracking)
          PopupMenuItem(
            value: _MenuAction.togglePrivate,
            child: ChapterMenuRow(
              icon: trackRecord.private
                  ? FluentIcons.eye_24_regular
                  : FluentIcons.eye_off_24_regular,
              label: trackRecord.private
                  ? l10n.trackMarkPublic
                  : l10n.trackMarkPrivate,
            ),
          ),
        PopupMenuItem(
          value: _MenuAction.remove,
          child: ChapterMenuRow(
            icon: FluentIcons.delete_24_regular,
            label: l10n.trackRemoveEntry,
          ),
        ),
      ],
    );
    if (action == null || !button.mounted) return;
    await _handleMenuAction(button, ref, repo, action);
  }

  Future<void> _handleMenuAction(
    BuildContext context,
    WidgetRef ref,
    TrackerRepository repo,
    _MenuAction action,
  ) async {
    switch (action) {
      case _MenuAction.open:
        await launchUrlInWeb(
          context,
          trackRecord.remoteUrl,
          ref.read(toastProvider),
        );

      case _MenuAction.refresh:
        await AppUtils.guard(
          () => repo.fetch(trackRecord.id),
          ref.read(toastProvider),
        );
        if (!context.mounted) return;
        ref.invalidate(mangaTrackRecordsProvider(mangaId: mangaId));
        // Asked for, so it offers again what was turned down before.
        await offerTrackerProgress(context, ref, mangaId, always: true);

      case _MenuAction.togglePrivate:
        await _doUpdate(
          ref,
          context,
          () => repo.update(
            recordId: trackRecord.id,
            private: !trackRecord.private,
          ),
        );

      case _MenuAction.changeEntry:
        if (!context.mounted) return;
        await showAppBottomSheet<void>(
          context: context,
          builder: (_) => TrackerSearch(
            mangaId: mangaId,
            mangaTitle: trackRecord.title,
            tracker: tracker,
            title: context.l10n.trackChangeEntry,
            onBound: () {
              ref.invalidate(mangaTrackRecordsProvider(mangaId: mangaId));
            },
          ),
        );

      case _MenuAction.remove:
        if (!context.mounted) return;
        final deleteRemote = await _showRemoveDialog(context);
        if (deleteRemote == null) return; // cancelled
        if (!context.mounted) return;
        await _doUpdate(
          ref,
          context,
          () => repo.unbind(
            recordId: trackRecord.id,
            deleteRemoteTrack: deleteRemote,
          ),
        );
    }
  }

  /// null cancels; otherwise the result selects whether to delete the remote track too.
  Future<bool?> _showRemoveDialog(BuildContext context) async {
    bool deleteRemote = false;
    return showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AdaptiveAppAlert(
          title: Text(ctx.l10n.trackRemoveConfirmTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(ctx.l10n.trackRemoveConfirmBody(tracker.name)),
              if (tracker.supportsTrackDeletion) ...[
                const SizedBox(height: 8),
                CheckboxListTile(
                  value: deleteRemote,
                  onChanged: (v) => setState(() => deleteRemote = v ?? false),
                  title: Text(ctx.l10n.trackRemoveAlsoOnRemote(tracker.name)),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(null),
              child: Text(ctx.l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(deleteRemote),
              child: Text(ctx.l10n.remove),
            ),
          ],
        ),
      ),
      animationStyle: context.motionStyle,
    );
  }
}

enum _MenuAction { open, refresh, togglePrivate, changeEntry, remove }

/// Where a menu opened from [context]'s widget hangs.
RelativeRect _anchor(BuildContext context) {
  final box = context.findRenderObject()! as RenderBox;
  final overlay =
      Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
  return RelativeRect.fromRect(
    box.localToGlobal(Offset.zero, ancestor: overlay) & box.size,
    Offset.zero & overlay.size,
  );
}

Future<T?> _pick<T>(
  BuildContext tile,
  List<({T value, String title})> options,
  T current,
) => showAppleGlassMenu<T>(
  context: tile,
  position: _anchor(tile),
  initialValue: current,
  popUpAnimationStyle: tile.motionStyle,
  constraints: BoxConstraints(maxWidth: math.max(_width(tile), 220)),
  items: [
    for (final option in options)
      CheckedPopupMenuItem(
        value: option.value,
        checked: option.value == current,
        child: Text(option.title),
      ),
  ],
);

double _width(BuildContext context) =>
    (context.findRenderObject() as RenderBox?)?.size.width ?? 0;

/// Kuchie has read further than the tracker shows: one tap brings it level.
class _ReadFurther extends StatelessWidget {
  const _ReadFurther({required this.chapter, required this.onUpdate});

  final String chapter;
  final VoidCallback onUpdate;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colorScheme;
    return Material(
      color: colors.primary.withValues(alpha: .14),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onUpdate,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(
                FluentIcons.arrow_sync_24_regular,
                size: 18,
                color: colors.primary,
              ),
              const SizedBox(width: 8),
              Expanded(child: Text(context.l10n.trackKuchieAt(chapter))),
              const SizedBox(width: 8),
              Text(
                context.l10n.update,
                style: context.textTheme.labelLarge?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A label over its value; menus show ⌃⌄, dates a calendar or ⓧ to clear.
class _Tile extends StatelessWidget {
  const _Tile({
    required this.label,
    required this.value,
    required this.onTap,
    this.menu = false,
    this.onClear,
  });

  final String label;
  final String value;
  final bool menu;

  /// Gets the tile's own context, where a menu hangs from.
  final void Function(BuildContext tile)? onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colorScheme;
    final onTap = this.onTap;
    final onClear = this.onClear;
    return Semantics(
      button: onTap != null,
      label: label,
      value: value,
      excludeSemantics: onClear == null,
      child: Material(
        color: colors.onSurface.withValues(alpha: .06),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap == null ? null : () => onTap(context),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 9, 6, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 3),
                      // A long date shrinks a little instead of being cut.
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          value,
                          maxLines: 1,
                          style: context.textTheme.titleMedium,
                        ),
                      ),
                    ],
                  ),
                ),
                if (onClear != null)
                  // Small, so the date beside it keeps its room.
                  Semantics(
                    button: true,
                    label: MaterialLocalizations.of(
                      context,
                    ).deleteButtonTooltip,
                    excludeSemantics: true,
                    child: InkResponse(
                      onTap: onClear,
                      radius: 18,
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          FluentIcons.dismiss_circle_20_filled,
                          size: 18,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Icon(
                      menu
                          ? FluentIcons.chevron_up_down_20_regular
                          : FluentIcons.calendar_24_regular,
                      size: 16,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Types an exact chapter, for jumps − and + would take long for.
Future<double?> _editChapters(
  BuildContext context,
  double chaptersRead,
  int totalChapters,
) async {
  final controller = TextEditingController(
    text: trackerChapterLabel(chaptersRead),
  );
  final result = await showDialog<double>(
    context: context,
    builder: (ctx) => AdaptiveAppAlert(
      title: Text(ctx.l10n.trackChaptersRead),
      content: TextField(
        controller: controller,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
        decoration: totalChapters > 0
            ? InputDecoration(suffixText: '/ $totalChapters')
            : null,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(ctx.l10n.cancel),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(ctx).pop(double.tryParse(controller.text)),
          child: Text(ctx.l10n.save),
        ),
      ],
    ),
    animationStyle: context.motionStyle,
  );
  return result;
}
