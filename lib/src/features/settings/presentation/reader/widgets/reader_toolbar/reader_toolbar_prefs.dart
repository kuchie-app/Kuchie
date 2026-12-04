import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart';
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

  bool get changesChapter =>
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

/// Buttons that fit in one row on the narrowest phone.
const kReaderToolbarCapacity = 6;

enum ReaderToolbarPlace { row, start, end }

/// Which buttons the toolbar has, and where: in a row of their own, or at an
/// end of the seek bar.
@immutable
class ReaderToolbarLayout {
  const ReaderToolbarLayout(this.row, {this.start, this.end});

  /// Unknown and repeated names are dropped. Settings is always there, so the
  /// reader can never lose its way back to it.
  factory ReaderToolbarLayout.fromNames(List<String>? names) {
    if (names == null || names.isEmpty) return standard;
    final byName = ReaderToolbarButton.values.asNameMap();
    final seen = <ReaderToolbarButton>{};
    final row = <ReaderToolbarButton>[];
    ReaderToolbarButton? start;
    ReaderToolbarButton? end;
    for (final name in names) {
      final [id, ...place] = name.split(_at);
      final button = byName[id];
      if (button == null || !seen.add(button)) continue;
      // Saved without a place, a chapter button sits at its own end.
      final at = place.firstOrNull ?? _ownPlace(button).name;
      if (at == ReaderToolbarPlace.start.name) {
        start = button;
      } else if (at == ReaderToolbarPlace.end.name) {
        end = button;
      } else {
        row.add(button);
      }
    }
    if (seen.add(ReaderToolbarButton.settings)) {
      row.add(ReaderToolbarButton.settings);
    }
    return ReaderToolbarLayout(row, start: start, end: end);
  }

  static const standard = ReaderToolbarLayout(
    [ReaderToolbarButton.bookmark, ReaderToolbarButton.settings],
    start: ReaderToolbarButton.previousChapter,
    end: ReaderToolbarButton.nextChapter,
  );

  static const compact = ReaderToolbarLayout(
    [],
    start: ReaderToolbarButton.bookmark,
    end: ReaderToolbarButton.settings,
  );

  static const _at = '@';

  static ReaderToolbarPlace _ownPlace(ReaderToolbarButton button) =>
      switch (button) {
        ReaderToolbarButton.previousChapter => ReaderToolbarPlace.start,
        ReaderToolbarButton.nextChapter => ReaderToolbarPlace.end,
        _ => ReaderToolbarPlace.row,
      };

  final List<ReaderToolbarButton> row;
  final ReaderToolbarButton? start;
  final ReaderToolbarButton? end;

  List<String> get names => [
    if (start case final button?)
      '${button.name}$_at${ReaderToolbarPlace.start.name}',
    for (final button in row)
      '${button.name}$_at${ReaderToolbarPlace.row.name}',
    if (end case final button?)
      '${button.name}$_at${ReaderToolbarPlace.end.name}',
  ];

  bool contains(ReaderToolbarButton button) =>
      row.contains(button) || start == button || end == button;

  bool get full =>
      row.length >= kReaderToolbarCapacity && start != null && end != null;

  ReaderToolbarLayout remove(ReaderToolbarButton button) => ReaderToolbarLayout(
    [...row]..remove(button),
    start: start == button ? null : start,
    end: end == button ? null : end,
  );

  /// Chapter buttons go to their own end of the seek bar while it is free,
  /// everything else to the row while that has room.
  ReaderToolbarLayout add(ReaderToolbarButton button) {
    if (full || contains(button)) return this;
    final own = _ownPlace(button);
    final toEnd = end == null && own == ReaderToolbarPlace.end;
    final toStart = start == null && own == ReaderToolbarPlace.start;
    if (!toEnd && !toStart && row.length < kReaderToolbarCapacity) {
      return ReaderToolbarLayout([...row, button], start: start, end: end);
    }
    return toEnd || start != null
        ? ReaderToolbarLayout(row, start: start, end: button)
        : ReaderToolbarLayout(row, start: button, end: end);
  }

  /// Puts [button], which is on the toolbar, somewhere else on it. Where there
  /// is no room it changes places with the button there.
  ReaderToolbarLayout move(
    ReaderToolbarButton button,
    ReaderToolbarPlace place, [
    int index = 0,
  ]) {
    final slots = [start, end, ...row];
    final from = slots.indexOf(button);
    final to = switch (place) {
      ReaderToolbarPlace.start => 0,
      ReaderToolbarPlace.end => 1,
      ReaderToolbarPlace.row => 2 + index,
    };
    final insert =
        place == ReaderToolbarPlace.row &&
        (from >= 2 || row.length < kReaderToolbarCapacity);
    if (insert) {
      from >= 2 ? slots.removeAt(from) : slots[from] = null;
      slots.insert(to.clamp(2, slots.length), button);
    } else {
      final target = to.clamp(0, slots.length - 1);
      slots[from] = slots[target];
      slots[target] = button;
    }
    return ReaderToolbarLayout(
      [...slots.skip(2).nonNulls],
      start: slots[0],
      end: slots[1],
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ReaderToolbarLayout && listEquals(other.names, names);

  @override
  int get hashCode => Object.hashAll(names);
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

  void save(ReaderToolbarLayout layout) => update(layout.names);
}

/// The reader's own toolbar, used by the Custom style.
@riverpod
ReaderToolbarLayout customReaderToolbar(Ref ref) =>
    ReaderToolbarLayout.fromNames(ref.watch(readerToolbarButtonNamesProvider));

/// The Classic toolbar. The full-width bar on devices without Liquid Glass has
/// no other place for the quick actions, so it carries them too.
ReaderToolbarLayout classicReaderToolbar({
  required bool floating,
  required bool paged,
  required bool doublePages,
}) => floating
    ? ReaderToolbarLayout.standard
    : ReaderToolbarLayout(
        [
          ReaderToolbarButton.chapters,
          ReaderToolbarButton.readingMode,
          ReaderToolbarButton.cropBorders,
          if (paged) ReaderToolbarButton.pageLayout,
          if (doublePages) ReaderToolbarButton.offsetPages,
          ReaderToolbarButton.settings,
        ],
        start: ReaderToolbarButton.previousChapter,
        end: ReaderToolbarButton.nextChapter,
      );
