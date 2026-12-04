import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../../../constants/db_keys.dart';
import '../../../../../../constants/enum.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/mixin/shared_preferences_client_mixin.dart';

part 'reader_toolbar_prefs.g.dart';

/// Everything the reader's bottom toolbar can hold. Saved by name, so the
/// order here is free to change.
enum ReaderToolbarButton {
  bookmark(FluentIcons.bookmark_24_regular, 'bookmark'),
  chapters(FluentIcons.text_number_list_ltr_24_regular, 'list.number'),
  previousChapter(FluentIcons.previous_24_regular, 'chevron.left'),
  nextChapter(FluentIcons.next_24_regular, 'chevron.right'),
  settings(FluentIcons.settings_24_regular, 'gearshape'),
  autoScroll(FluentIcons.play_circle_24_regular, 'play.circle'),
  holdToScroll(FluentIcons.tap_single_24_regular, 'hand.tap'),
  cropBorders(FluentIcons.crop_24_regular, 'crop'),
  readingMode(FluentIcons.book_open_24_regular, 'book'),
  pageLayout(FluentIcons.document_one_page_24_regular, 'doc'),
  offsetPages(FluentIcons.arrow_swap_24_regular, 'arrow.left.arrow.right'),
  rotation(FluentIcons.phone_update_24_regular, 'rotate.right'),
  tapZones(FluentIcons.grid_24_regular, 'square.grid.3x3'),
  background(FluentIcons.dark_theme_24_regular, 'circle.lefthalf.filled'),
  sidePadding(
    FluentIcons.auto_fit_width_24_regular,
    'arrow.left.and.right.square',
  ),
  webView(FluentIcons.globe_24_regular, 'globe'),
  share(FluentIcons.share_24_regular, 'square.and.arrow.up'),
  close(FluentIcons.dismiss_24_regular, 'xmark');

  const ReaderToolbarButton(this.icon, this.symbol);

  final IconData icon;

  /// The SF Symbol shown on Liquid Glass.
  final String symbol;

  /// Sits beside the seek bar instead of in the row above it.
  bool get besideSeekBar =>
      this == ReaderToolbarButton.previousChapter ||
      this == ReaderToolbarButton.nextChapter;

  String toLocale(BuildContext context) {
    final l10n = context.l10n;
    return switch (this) {
      ReaderToolbarButton.bookmark => l10n.bookmark,
      ReaderToolbarButton.chapters => l10n.includeChapters,
      ReaderToolbarButton.previousChapter => l10n.hotkeyReaderPrevChapter,
      ReaderToolbarButton.nextChapter => l10n.hotkeyReaderNextChapter,
      ReaderToolbarButton.settings => l10n.settings,
      ReaderToolbarButton.autoScroll => l10n.autoScroll,
      ReaderToolbarButton.holdToScroll => l10n.holdToScroll,
      ReaderToolbarButton.cropBorders => l10n.cropBorders,
      ReaderToolbarButton.readingMode => l10n.readerMode,
      ReaderToolbarButton.pageLayout => l10n.pageLayout,
      ReaderToolbarButton.offsetPages => l10n.offsetDoublePages,
      ReaderToolbarButton.rotation => l10n.readerSectionRotation,
      ReaderToolbarButton.tapZones => l10n.readerSectionTapZones,
      ReaderToolbarButton.background => l10n.readerBackgroundColor,
      ReaderToolbarButton.sidePadding => l10n.sidePadding,
      ReaderToolbarButton.webView => l10n.openChapterInWebView,
      ReaderToolbarButton.share => l10n.shareChapterLink,
      ReaderToolbarButton.close => l10n.closeReader,
    };
  }
}

/// Buttons that fit in one row on the narrowest phone, Settings included.
const kReaderToolbarCapacity = 6;

const kDefaultReaderToolbar = [
  ReaderToolbarButton.bookmark,
  ReaderToolbarButton.previousChapter,
  ReaderToolbarButton.nextChapter,
  ReaderToolbarButton.settings,
];

/// Reads saved names: unknown and repeated ones are dropped, and Settings is
/// always there, last, so the reader can never lose its way back to it.
List<ReaderToolbarButton> readerToolbarFromNames(List<String>? names) {
  if (names == null || names.isEmpty) return kDefaultReaderToolbar;
  final byName = ReaderToolbarButton.values.asNameMap();
  final buttons = {for (final name in names) ?byName[name]}
    ..remove(ReaderToolbarButton.settings);
  return [...buttons, ReaderToolbarButton.settings];
}

@riverpod
class ReaderToolbarStyleKey extends _$ReaderToolbarStyleKey
    with SharedPreferenceEnumClientMixin<ReaderToolbarStyle> {
  @override
  ReaderToolbarStyle? build() => initialize(
    DBKeys.readerToolbarStyle,
    enumList: ReaderToolbarStyle.values,
  );
}

@riverpod
class ReaderToolbarButtonNames extends _$ReaderToolbarButtonNames
    with SharedPreferenceClientMixin<List<String>> {
  @override
  List<String>? build() => initialize(DBKeys.readerToolbarButtons);

  void save(List<ReaderToolbarButton> buttons) =>
      update([for (final button in buttons) button.name]);
}

/// The reader's own toolbar, used by the Custom style.
@riverpod
List<ReaderToolbarButton> customReaderToolbar(Ref ref) =>
    readerToolbarFromNames(ref.watch(readerToolbarButtonNamesProvider));

/// The Classic row. The full-width bar on devices without Liquid Glass has
/// no other place for the quick actions, so it carries them too.
List<ReaderToolbarButton> classicReaderToolbar({
  required bool floating,
  required bool paged,
  required bool doublePages,
}) => floating
    ? kDefaultReaderToolbar
    : [
        ReaderToolbarButton.previousChapter,
        ReaderToolbarButton.nextChapter,
        ReaderToolbarButton.chapters,
        ReaderToolbarButton.readingMode,
        ReaderToolbarButton.cropBorders,
        if (paged) ReaderToolbarButton.pageLayout,
        if (doublePages) ReaderToolbarButton.offsetPages,
        ReaderToolbarButton.settings,
      ];
