// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_hooks/flutter_hooks.dart' hide useTabController;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_hooks/material_hooks.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../widgets/app_bottom_sheet.dart';
import '../../../../../../widgets/ios/apple_glass_segments.dart';
import '../../../../../../widgets/touch_tab_pager.dart';
import '../../controller/auto_webtoon.dart';
import '../../controller/reader_preview_channel.dart';
import '../../controller/reader_settings_model.dart';
import 'tabs/custom_filter_tab.dart';
import 'tabs/general_tab.dart';
import 'tabs/reading_mode_tab.dart';

/// The bars make way while this is open and the page keeps its colours, so a
/// change shows on it at once.
Future<void> showReaderSettingsSheet({
  required BuildContext context,
  required WidgetRef ref,
  required int mangaId,
  String? localSeriesId,
  ReaderFormatMetadata? localFormat,
  required ValueNotifier<bool> visibility,
  bool? barsVisible,
  ValueChanged<bool>? onKoReaderSync,
}) {
  // [barsVisible] is from the panel this one was opened from, which has
  // already put them away.
  final wasVisible = barsVisible ?? visibility.value;
  visibility.value = false;

  void dismiss() {
    // Clear global drafts even after disposal so the next reader cannot inherit them.
    final brightnessDraft = readerBrightnessPreview.value;
    final colorDraft = readerColorFilterPreview.value;
    readerBrightnessPreview.value = null;
    readerColorFilterPreview.value = null;
    // Reader gone (e.g. volume-key chapter change) → ref is dead.
    if (!context.mounted) return;
    // Commit any slider draft interrupted by sheet dismissal.
    final model = ref.read(
      readerSettingsModelProvider(
        mangaId,
        localSeriesId: localSeriesId,
      ).notifier,
    );
    if (brightnessDraft != null) {
      model.setCustomBrightnessValue(brightnessDraft);
    }
    if (colorDraft != null) model.setColorFilterValue(colorDraft);
    visibility.value = wasVisible;
  }

  return showAppBottomSheet<void>(
    context: context,
    useRootNavigator: false,
    barrierColor: Colors.transparent,
    toBottomEdge: true,
    builder: (_) => ReaderSettingsDialog(
      mangaId: mangaId,
      localSeriesId: localSeriesId,
      localFormat: localFormat,
      onKoReaderSync: onKoReaderSync,
    ),
  ).whenComplete(dismiss);
}

class ReaderSettingsDialog extends HookWidget {
  const ReaderSettingsDialog({
    super.key,
    required this.mangaId,
    this.localSeriesId,
    this.localFormat,
    this.onKoReaderSync,
  });

  final int mangaId;
  final String? localSeriesId;
  final ReaderFormatMetadata? localFormat;
  final ValueChanged<bool>? onKoReaderSync;

  @override
  Widget build(BuildContext context) {
    final tabController = useTabController(initialLength: 3);

    final labels = [
      context.l10n.readerMode,
      context.l10n.general,
      context.l10n.customFilter,
    ];
    final tabs = TabBar(
      controller: tabController,
      tabAlignment: TabAlignment.start,
      isScrollable: true,
      tabs: [for (final label in labels) Tab(text: label)],
    );

    return FractionallySizedBox(
      heightFactor: context.isLandscape ? 0.88 : 0.63,
      child: Column(
        children: [
          AppSheetHeader(title: context.l10n.migrateReaderSettings),
          AnimatedBuilder(
            animation: tabController,
            builder: (context, _) => AppleGlassSegments(
              labels: labels,
              selectedIndex: tabController.index,
              onSelected: tabController.animateTo,
              fallback: tabs,
              scrollable: true,
            ),
          ),
          Expanded(
            child: TouchTabPager(
              controller: tabController,
              children: [
                ReadingModeTab(
                  mangaId: mangaId,
                  localSeriesId: localSeriesId,
                  localFormat: localFormat,
                ),
                GeneralTab(
                  mangaId: mangaId,
                  localSeriesId: localSeriesId,
                  onKoReaderSync: onKoReaderSync,
                ),
                CustomFilterTab(mangaId: mangaId, localSeriesId: localSeriesId),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
