import 'dart:math' as math;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../graphql/__generated__/schema.graphql.dart';
import '../../../../../routes/router_config.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/misc/app_utils.dart';
import '../../../../../utils/misc/toast/toast.dart';
import '../../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../../../widgets/emoticons.dart';
import '../../../../../widgets/fluent_expansion_tile.dart';
import '../../../../../widgets/ios/apple_glass_floating_header.dart';
import '../../../../../widgets/ios/apple_glass_toolbar.dart';
import '../../../../../widgets/kuchie_character_motion.dart';
import '../../../../../widgets/popup_widgets/confirm_action.dart';
import '../../../../../widgets/scroll_bottom_inset.dart';
import '../../../../../widgets/selection_action_bar.dart';
import '../../../../account/data/account_providers.dart';
import '../../../../browse_center/presentation/source/controller/source_controller.dart';
import '../../../domain/downloads/downloads_model.dart';
import '../../../domain/downloads_queue/downloads_queue_model.dart';
import '../controller/downloads_controller.dart';
import 'download_progress_list_tile.dart';
import 'only_my_downloads.dart';

class ServerDownloadsBody extends HookConsumerWidget {
  const ServerDownloadsBody({
    super.key,
    required this.downloadsChapterIds,
    required this.queueStatus,
    required this.toast,
  });

  final List<int> downloadsChapterIds;

  /// Use the queue query because mass enqueue can silence the live feed for minutes.
  final AsyncValue<DownloadStatusDto?> queueStatus;

  final Toast? toast;

  Widget _header(
    BuildContext context,
    bool denied,
    bool manageAll,
    int downloadsCount,
    Widget? pausedStatus,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (denied)
        ListTile(subtitle: Text(context.l10n.accountPermissionDenied)),
      ?pausedStatus,
      ListTile(
        dense: true,
        leading: const Icon(FluentIcons.arrow_download_24_regular),
        title: Text(context.l10n.downloadsQueue),
        trailing: Text("$downloadsCount"),
      ),
      if (manageAll) const OnlyMyDownloadsTile(),
    ],
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final headerInset = AppleGlassFloatingHeader.insetOf(context);
    final endRoom = math.max(88.0, scrollBottomInset(context, extra: 8));
    final access = ref.watch(settledAccountAccessProvider);
    final canDownload = access.allows(Enum$UserPermission.DOWNLOAD_CHAPTERS);
    final denied = access.denies(Enum$UserPermission.DOWNLOAD_CHAPTERS);
    final onlyMine = ref.watch(onlyMyDownloadsProvider).ifNull();
    final visibility = ref.watch(downloadsVisibilityProvider);
    // Single-user servers have no accounts to tell apart; they manage everything.
    final manageAll = visibility.manageAll;
    final mineIds = visibility.mineIds;
    final mineSet = mineIds.toSet();
    final foreignIds = [
      for (final id in downloadsChapterIds)
        if (!mineSet.contains(id)) id,
    ];
    final grouped = manageAll && onlyMine && foreignIds.isNotBlank;
    final visibleIds = visibility.visibleIds;
    final pausedStatus =
        visibleIds.isNotEmpty &&
            ref.watch(downloaderRunStateProvider) == DownloaderState.STOPPED
        ? ListTile(
            leading: const KuchieCharacterMotion(
              phase: KuchieCharacterPhase.downloadPaused,
              width: 68,
            ),
            title: Text(context.l10n.notificationDownloadsPausedTitle),
          )
        : null;
    final desktop = context.usesDesktopShell;
    final sourceIds = desktop ? ref.watch(downloadsSourceIdsProvider) : null;
    final sources = desktop ? ref.watch(sourceListProvider).value : null;
    final selection = useState<Set<int>>({});
    final foreignExpanded = useState(false);
    final anchor = useRef<int?>(null);
    final selectableIds = grouped && !foreignExpanded.value
        ? mineIds
        : visibleIds;
    final liveIds = selectableIds.toSet();
    final selectedIds = selectableIds.where(selection.value.contains).toList();
    final selecting = selectedIds.isNotEmpty;
    final selectionFocus = useFocusNode();
    usePruneSelection(selection, liveIds, context);
    useEffect(() {
      if (selecting) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) selectionFocus.requestFocus();
        });
      }
      return null;
    }, [selecting]);
    final displayIds = <int>[];
    void clear() => selection.value = {};
    void toggle(int id) {
      final next = {...selection.value};
      if (desktop &&
          HardwareKeyboard.instance.isShiftPressed &&
          anchor.value != null &&
          displayIds.contains(anchor.value)) {
        final start = displayIds.indexOf(anchor.value!);
        final end = displayIds.indexOf(id);
        next.addAll(
          displayIds.sublist(
            start < end ? start : end,
            (start > end ? start : end) + 1,
          ),
        );
      } else {
        if (!next.add(id)) next.remove(id);
        anchor.value = id;
      }
      selection.value = next;
    }

    Widget queueTile(int id, int dragIndex) => DownloadProgressListTile(
      key: ValueKey('$id'),
      chapterId: id,
      toast: toast,
      index: downloadsChapterIds.indexOf(id),
      dragIndex: dragIndex,
      downloadsCount: downloadsChapterIds.length,
      selecting: selecting,
      selected: selection.value.contains(id),
      onSelect: () => toggle(id),
      onTap: () {
        if (selecting || (desktop && AppUtils.isMultiSelectPressed())) {
          toggle(id);
        } else {
          final mangaId = ref.read(downloadsFromIdProvider(id))?.manga.id;
          if (mangaId != null) MangaRoute(mangaId: mangaId).push(context);
        }
      },
    );
    final cancelSelected = !canDownload
        ? null
        : () async {
            if (selectedIds.length > 1) {
              if (!await confirmAction(
                    context,
                    title: context.l10n.cancelDownloadsTitle(
                      selectedIds.length,
                    ),
                    message: context.l10n.cancelDownloadsMessage,
                    action: context.l10n.cancelDownloads,
                    destructive: true,
                  ) ||
                  !context.mounted) {
                return;
              }
            }
            final message = context.l10n.stillRequestedByAnotherAccount;
            final result = await AsyncValue.guard(
              () => ref
                  .read(downloadsMapProvider.notifier)
                  .cancelQueuedChapters(selectedIds),
            );
            result.showToastOnError(toast);
            if ((result.value ?? const <int>{}).isNotEmpty) {
              toast?.show(message);
            }
            clear();
          };
    void selectAll() => selection.value = liveIds;
    final leading = <Widget>[
      IconButton(
        tooltip: context.l10n.clearSelection,
        onPressed: clear,
        icon: const Icon(FluentIcons.dismiss_24_regular),
      ),
      Text(
        context.l10n.numSelected(selectedIds.length),
        style: context.textTheme.titleSmall,
      ),
      IconButton(
        tooltip: context.l10n.selectAll,
        icon: const Icon(FluentIcons.select_all_on_24_regular),
        onPressed: selectAll,
      ),
    ];
    final moves = [
      for (final toTop in [true, false])
        (
          id: toTop ? 'selection-to-top' : 'selection-to-bottom',
          label: toTop ? context.l10n.moveToTop : context.l10n.moveToBottom,
          symbol: toTop ? 'arrow.up.to.line' : 'arrow.down.to.line',
          icon: toTop
              ? FluentIcons.arrow_up_24_regular
              : FluentIcons.arrow_down_24_regular,
          run: canDownload
              ? () => ref
                    .read(downloadsMapProvider.notifier)
                    .moveChapters(selectedIds, toTop: toTop)
              : null,
        ),
    ];
    final desktopActions = <Widget>[
      for (final move in moves)
        TextButton.icon(
          icon: Icon(move.icon),
          label: Text(move.label),
          onPressed: move.run,
        ),
      TextButton.icon(
        style: TextButton.styleFrom(
          foregroundColor: context.theme.colorScheme.error,
        ),
        icon: const Icon(Icons.close),
        label: Text(context.l10n.cancel),
        onPressed: cancelSelected,
      ),
    ];
    Map<String?, List<int>> groupBySource(List<int> ids) {
      final groups = <String?, List<int>>{};
      for (final id in ids) {
        groups.putIfAbsent(sourceIds?[id], () => []).add(id);
      }
      return groups;
    }

    // Rows are built as they scroll into view: a queue can hold thousands.
    Widget queueRows(List<int> ids, {required bool canMove}) =>
        SliverReorderableList(
          itemCount: ids.length,
          itemBuilder: (context, index) => queueTile(ids[index], index),
          proxyDecorator: (child, _, animation) => AnimatedBuilder(
            animation: animation,
            child: child,
            builder: (_, child) => Material(
              elevation: 6 * Curves.easeInOut.transform(animation.value),
              child: child,
            ),
          ),
          onReorderItem: !canMove
              ? (_, _) {}
              : (oldIndex, newIndex) {
                  final target = newIndex >= ids.length
                      ? downloadsChapterIds.length
                      : downloadsChapterIds.indexOf(ids[newIndex]);
                  ref
                      .read(downloadsMapProvider.notifier)
                      .reorder(ids[oldIndex], target);
                },
        );

    List<Widget> desktopGroups(List<int> ids) => [
      for (final group in groupBySource(ids).entries) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              8,
              16,
              8,
              8,
            ).onDesktopPageLine(context),
            child: Row(
              children: [
                Text(
                  sources
                          ?.where((source) => source.id == group.key)
                          .firstOrNull
                          ?.name ??
                      context.l10n.unknownSource,
                  style: context.textTheme.titleSmall,
                ),
                const SizedBox(width: 12),
                Text(
                  '${group.value.length}',
                  style: TextStyle(
                    color: context.theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        queueRows(group.value, canMove: canDownload && !selecting),
      ],
    ];
    Widget foreignHeader() => SliverToBoxAdapter(
      child: FluentExpansionTile(
        initiallyExpanded: foreignExpanded.value,
        onExpansionChanged: (expanded) => foreignExpanded.value = expanded,
        title: Text('${context.l10n.notInYourLibrary} (${foreignIds.length})'),
        children: const [],
      ),
    );

    if (desktop) {
      for (final ids in [
        grouped ? mineIds : visibleIds,
        if (grouped && foreignExpanded.value) foreignIds,
      ]) {
        displayIds.addAll(groupBySource(ids).values.expand((group) => group));
      }
    } else {
      displayIds.addAll(
        grouped
            ? [...mineIds, if (foreignExpanded.value) ...foreignIds]
            : visibleIds,
      );
    }
    final body = queueStatus.showUiWhenData(
      context,
      (data) {
        if (data == null) {
          return Emoticons(
            title: context.l10n.errorSomethingWentWrong,
            illustration: KuchieCharacterPhase.fetchFailed,
          );
        } else if (visibleIds.isBlank) {
          return Emoticons(
            title: context.l10n.noDownloads,
            illustration: KuchieCharacterPhase.empty,
          );
        } else {
          final downloadsCount =
              (manageAll ? downloadsChapterIds.length : visibleIds.length)
                  .getValueOnNullOrNegative();
          Future<void> onRefresh() =>
              ref.refresh(downloadStatusProvider.future);
          if (desktop) {
            return DesktopCentredColumn(
              child: RefreshIndicator(
                onRefresh: onRefresh,
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(0, 8, 16, 24),
                      sliver: SliverMainAxisGroup(
                        slivers: [
                          SliverToBoxAdapter(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (denied)
                                  ListTile(
                                    subtitle: Text(
                                      context.l10n.accountPermissionDenied,
                                    ),
                                  ),
                                if (selecting)
                                  SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: Row(
                                      children: [...leading, ...desktopActions],
                                    ),
                                  )
                                else
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 8,
                                    ).onDesktopPageLine(context),
                                    child: Row(
                                      children: [
                                        Text(
                                          context.l10n.downloadsQueue,
                                          style: context.textTheme.titleMedium,
                                        ),
                                        const SizedBox(width: 8),
                                        DecoratedBox(
                                          decoration: BoxDecoration(
                                            color: context
                                                .theme
                                                .colorScheme
                                                .secondaryContainer,
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                          ),
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 7,
                                              vertical: 1,
                                            ),
                                            child: Text(
                                              '$downloadsCount',
                                              style:
                                                  context.textTheme.labelSmall,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                if (manageAll) const OnlyMyDownloadsTile(),
                                ?pausedStatus,
                              ],
                            ),
                          ),
                          ...desktopGroups(grouped ? mineIds : visibleIds),
                          if (grouped) foreignHeader(),
                          if (grouped && foreignExpanded.value)
                            ...desktopGroups(foreignIds),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }
          if (!grouped) {
            return RefreshIndicator(
              onRefresh: onRefresh,
              edgeOffset: headerInset,
              child: ReorderableListView.builder(
                buildDefaultDragHandles: false,
                padding: EdgeInsets.only(top: headerInset, bottom: endRoom),
                header: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _header(
                      context,
                      denied,
                      manageAll,
                      downloadsCount,
                      pausedStatus,
                    ),
                    const Divider(height: 1),
                  ],
                ),
                onReorderItem: !canDownload
                    ? (_, _) {}
                    : (oldIndex, newIndex) {
                        if (manageAll) {
                          ref
                              .read(downloadsMapProvider.notifier)
                              .reorder(visibleIds[oldIndex], newIndex);
                          return;
                        }
                        final target = newIndex >= visibleIds.length
                            ? downloadsChapterIds.length
                            : downloadsChapterIds.indexOf(visibleIds[newIndex]);
                        ref
                            .read(downloadsMapProvider.notifier)
                            .reorder(visibleIds[oldIndex], target);
                      },
                itemBuilder: (context, index) =>
                    queueTile(visibleIds[index], index),
                itemCount: visibleIds.length,
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: onRefresh,
            edgeOffset: headerInset,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.only(top: headerInset, bottom: endRoom),
                  sliver: SliverMainAxisGroup(
                    slivers: [
                      SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _header(
                              context,
                              denied,
                              manageAll,
                              downloadsCount,
                              pausedStatus,
                            ),
                            const Divider(height: 1),
                          ],
                        ),
                      ),
                      queueRows(mineIds, canMove: canDownload),
                      foreignHeader(),
                      if (foreignExpanded.value)
                        SliverList.builder(
                          itemCount: foreignIds.length,
                          itemBuilder: (context, index) =>
                              queueTile(foreignIds[index], index),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }
      },
      refresh: () {
        ref.invalidate(downloadStatusProvider);
        ref.invalidate(downloadUpdatesProvider);
      },
      showGenericError: true,
    );
    return SelectionBarHost(
      selecting: selecting,
      onClear: clear,
      bar: !selecting || desktop
          ? null
          : SelectionActionBar(
              count: selectedIds.length,
              onClear: clear,
              onSelectAll: selectAll,
              actions: [
                for (final move in moves)
                  AppleGlassToolbarAction(
                    id: move.id,
                    symbol: move.symbol,
                    label: move.label,
                    fallbackIcon: move.icon,
                    onPressed: move.run,
                  ),
                AppleGlassToolbarAction(
                  id: 'selection-cancel',
                  symbol: 'xmark.circle',
                  label: context.l10n.cancelDownloads,
                  color: cancelSelected == null
                      ? null
                      : context.colorScheme.error,
                  fallbackIcon: FluentIcons.dismiss_circle_24_regular,
                  onPressed: cancelSelected,
                ),
              ],
            ),
      child: CallbackShortcuts(
        bindings: selecting
            ? {const SingleActivator(LogicalKeyboardKey.escape): clear}
            : const {},
        child: Focus(
          focusNode: selectionFocus,
          // A row paints its colour on the nearest Material. The page's own
          // showed it behind the cards above the list too.
          child: Material(
            type: MaterialType.transparency,
            clipBehavior: Clip.hardEdge,
            child: body,
          ),
        ),
      ),
    );
  }
}
