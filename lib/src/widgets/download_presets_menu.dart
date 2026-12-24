// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../features/manga_book/domain/chapter/chapter_download_presets.dart';
import '../utils/extensions/custom_extensions.dart';
import '../utils/motion/reduce_motion.dart';
import 'ios/apple_glass_popup_button.dart';
import 'ios/apple_glass_toolbar.dart';

String downloadPresetLabel(BuildContext context, DownloadPreset preset) =>
    switch (preset) {
      DownloadPreset.nextChapter => context.l10n.downloadNextChapter,
      DownloadPreset.next5 => context.l10n.downloadNextChaptersN(5),
      DownloadPreset.next10 => context.l10n.downloadNextChaptersN(10),
      DownloadPreset.next25 => context.l10n.downloadNextChaptersN(25),
      DownloadPreset.unread => context.l10n.downloadUnreadChapters,
      DownloadPreset.all => context.l10n.downloadAllChapters,
    };

/// The download choices every menu offers, in this order.
const shownDownloadPresets = [
  DownloadPreset.nextChapter,
  DownloadPreset.next5,
  DownloadPreset.next10,
  DownloadPreset.unread,
  DownloadPreset.all,
];

String _presetSymbol(DownloadPreset preset) => switch (preset) {
  DownloadPreset.nextChapter => 'arrow.down.circle',
  DownloadPreset.next5 ||
  DownloadPreset.next10 ||
  DownloadPreset.next25 => 'arrow.down.circle.dotted',
  DownloadPreset.unread => 'book',
  DownloadPreset.all => 'books.vertical',
};

IconData _presetIcon(DownloadPreset preset) => switch (preset) {
  DownloadPreset.nextChapter ||
  DownloadPreset.next5 ||
  DownloadPreset.next10 ||
  DownloadPreset.next25 => FluentIcons.arrow_download_24_regular,
  DownloadPreset.unread => FluentIcons.book_open_24_regular,
  DownloadPreset.all => FluentIcons.library_24_regular,
};

/// The same choices for the menu of a glass toolbar.
List<AppleGlassToolbarMenuItem> downloadPresetMenuItems(
  BuildContext context,
  ValueChanged<DownloadPreset>? onSelected,
) => [
  for (final preset in shownDownloadPresets)
    AppleGlassToolbarMenuItem(
      id: 'download-${preset.name}',
      title: downloadPresetLabel(context, preset),
      symbol: _presetSymbol(preset),
      fallbackIcon: _presetIcon(preset),
      onSelected: onSelected == null ? null : () => onSelected(preset),
    ),
];

class DownloadPresetsMenu extends StatelessWidget {
  const DownloadPresetsMenu({
    super.key,
    required this.onSelected,
    this.enabled = true,
    this.tooltip,
    this.onDevice = false,
  });

  final ValueChanged<DownloadPreset>? onSelected;
  final bool enabled;
  final String? tooltip;

  /// Saves on this device rather than on the server.
  final bool onDevice;

  @override
  Widget build(BuildContext context) {
    final canDownload = enabled && onSelected != null;
    return AppleGlassPopupButton<DownloadPreset>(
      enabled: canDownload,
      icon: Icon(
        onDevice
            ? FluentIcons.arrow_download_24_regular
            : FluentIcons.cloud_arrow_down_24_regular,
      ),
      tooltip:
          tooltip ??
          (canDownload
              ? context.l10n.downloadToServer
              : context.l10n.accountPermissionDenied),
      onSelected: onSelected,
      itemBuilder: (context) => [
        for (final preset in shownDownloadPresets)
          PopupMenuItem(
            value: preset,
            child: Text(downloadPresetLabel(context, preset)),
          ),
      ],
      popUpAnimationStyle: context.motionStyle,
    );
  }
}
