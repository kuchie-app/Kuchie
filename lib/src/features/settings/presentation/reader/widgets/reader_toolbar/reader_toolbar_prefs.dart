import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../../../constants/db_keys.dart';
import '../../../../../../constants/enum.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/mixin/shared_preferences_client_mixin.dart';
import '../../../../../local_collection/presentation/local_ui.dart';

part 'reader_toolbar_prefs.g.dart';

/// Everything the reader's bottom toolbar can hold. Saved by name, so the
/// order here is free to change.
enum ReaderToolbarButton {
  bookmark(FluentIcons.bookmark_24_regular, 'bookmark'),
  bookmarkChapter(Icons.collections_bookmark_outlined, 'bookmark.square'),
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
  sharpen(FluentIcons.image_sparkle_24_regular, 'wand.and.stars'),
  sidePadding(
    FluentIcons.auto_fit_width_24_regular,
    'arrow.left.and.right.square',
  ),
  translation(FluentIcons.translate_24_regular, 'translate'),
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

  /// Whether this device can use the button: Translation needs Apple's
  /// on-device translation, Sharpen the GPU pass the web build lacks.
  bool availableWith({required bool translation}) => switch (this) {
    ReaderToolbarButton.translation => translation,
    ReaderToolbarButton.sharpen => !kIsWeb,
    _ => true,
  };

  String toLocale(BuildContext context) {
    final l10n = context.l10n;
    return switch (this) {
      ReaderToolbarButton.bookmark => l10n.bookmark,
      ReaderToolbarButton.bookmarkChapter => localText(
        context,
        'Bookmark this chapter',
        'Tandai chapter ini',
      ),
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
      ReaderToolbarButton.sharpen => l10n.pageSharpen,
      ReaderToolbarButton.sidePadding => l10n.sidePadding,
      ReaderToolbarButton.translation => localText(
        context,
        'Translation',
        'Terjemahan',
      ),
      ReaderToolbarButton.webView => l10n.openChapterInWebView,
      ReaderToolbarButton.share => l10n.shareChapterLink,
      ReaderToolbarButton.close => l10n.closeReader,
    };
  }
}

/// The toolbar is a board of two rows with these many slots each. Slots are
/// numbered from the top left.
const kReaderToolbarColumns = 6;
const kReaderToolbarSlots = 2 * kReaderToolbarColumns;

/// Width and height of a button.
const kReaderToolbarButtonSize = 48.0;

const kReaderToolbarMinSeekBar = 3;

/// The page slider's slots, all in one row.
typedef ReaderToolbarSeekBar = ({int start, int length});

/// What the toolbar has, and in which slot.
@immutable
class ReaderToolbarLayout {
  const ReaderToolbarLayout(this.buttons, {this.seekBar, this.even = false});

  /// Also reads toolbars saved before there were slots: a row of buttons and
  /// one at each end of the seek bar. What it does not know is dropped.
  factory ReaderToolbarLayout.fromNames(List<String>? names) {
    if (names == null) return standard;
    final byName = ReaderToolbarButton.values.asNameMap();
    final buttons = <int, ReaderToolbarButton>{};
    final oldRow = <ReaderToolbarButton>[];
    ReaderToolbarSeekBar? seekBar;
    var old = false;
    for (final name in names) {
      final [id, ...place] = name.split(_at);
      final at = place.firstOrNull;
      if (id == _seekBarName) {
        final parts = (at ?? '').split(_by).map(int.tryParse).toList();
        if (parts case [
          final start?,
          final length?,
        ] when _seekBarFits(start, length)) {
          seekBar = (start: start, length: length);
        }
        continue;
      }
      final button = byName[id];
      if (button == null ||
          buttons.containsValue(button) ||
          oldRow.contains(button)) {
        continue;
      }
      final slot = int.tryParse(at ?? '');
      if (slot != null) {
        if (slot >= 0 && slot < kReaderToolbarSlots) buttons[slot] = button;
        continue;
      }
      old = true;
      if (at == 'start' ||
          at == null && button == ReaderToolbarButton.previousChapter) {
        buttons[kReaderToolbarColumns] = button;
      } else if (at == 'end' ||
          at == null && button == ReaderToolbarButton.nextChapter) {
        buttons[kReaderToolbarSlots - 1] = button;
      } else if (oldRow.length < kReaderToolbarColumns) {
        oldRow.add(button);
      }
    }
    if (old) {
      for (final (index, button) in oldRow.indexed) {
        final slot = oldRow.length == 1
            ? kReaderToolbarColumns - 1
            : (index * (kReaderToolbarColumns - 1) / (oldRow.length - 1))
                  .round();
        buttons[slot] = button;
      }
      seekBar = standard.seekBar;
    }
    if (seekBar case final bar?) {
      buttons.removeWhere((slot, _) => _covers(bar, slot));
    }
    return ReaderToolbarLayout(buttons, seekBar: seekBar);
  }

  static const standard = ReaderToolbarLayout(
    {
      0: ReaderToolbarButton.bookmark,
      5: ReaderToolbarButton.settings,
      6: ReaderToolbarButton.previousChapter,
      11: ReaderToolbarButton.nextChapter,
    },
    seekBar: (start: 7, length: 4),
  );

  static const compact = ReaderToolbarLayout(
    {6: ReaderToolbarButton.bookmark, 11: ReaderToolbarButton.settings},
    seekBar: (start: 7, length: 4),
  );

  static const _at = '@';
  static const _by = 'x';
  static const _seekBarName = 'seekBar';

  static int rowOf(int slot) => slot ~/ kReaderToolbarColumns;

  static bool _covers(ReaderToolbarSeekBar bar, int slot) =>
      slot >= bar.start && slot < bar.start + bar.length;

  static bool _seekBarFits(int start, int length) =>
      start >= 0 &&
      length >= kReaderToolbarMinSeekBar &&
      start + length <= kReaderToolbarSlots &&
      rowOf(start) == rowOf(start + length - 1);

  final Map<int, ReaderToolbarButton> buttons;
  final ReaderToolbarSeekBar? seekBar;

  /// Spreads the buttons of a row without the seek bar evenly.
  final bool even;

  List<String> get names => [
    for (final slot in buttons.keys.toList()..sort())
      '${buttons[slot]!.name}$_at$slot',
    if (seekBar case (:final start, :final length))
      '$_seekBarName$_at$start$_by$length',
  ];

  bool contains(ReaderToolbarButton button) => buttons.containsValue(button);

  bool isFree(int slot) =>
      !buttons.containsKey(slot) &&
      !(seekBar != null && _covers(seekBar!, slot));

  List<int> get freeSlots => [
    for (var slot = 0; slot < kReaderToolbarSlots; slot++)
      if (isFree(slot)) slot,
  ];

  bool rowIsEmpty(int row) =>
      !rowHasSeekBar(row) && !buttons.keys.any((slot) => rowOf(slot) == row);

  bool rowHasSeekBar(int row) =>
      seekBar != null && rowOf(seekBar!.start) == row;

  ReaderToolbarLayout remove(ReaderToolbarButton button) => ReaderToolbarLayout(
    {...buttons}..removeWhere((_, value) => value == button),
    seekBar: seekBar,
  );

  ReaderToolbarLayout removeSeekBar() => ReaderToolbarLayout(buttons);

  /// Puts [button] in [slot], whether or not it is on the toolbar already. It
  /// changes places with a button there, but never covers the seek bar.
  ReaderToolbarLayout place(ReaderToolbarButton button, int slot) {
    if (seekBar != null && _covers(seekBar!, slot)) return this;
    final next = {...buttons};
    final from = next.keys.where((key) => next[key] == button).firstOrNull;
    final other = next[slot];
    if (from == null && other != null) return this;
    if (from != null) next.remove(from);
    if (from != null && other != null) next[from] = other;
    next[slot] = button;
    return ReaderToolbarLayout(next, seekBar: seekBar);
  }

  /// The buttons beside the page of an iPhone Duo, from the top down. The
  /// chapters before and after this one are at the ends of a seek bar.
  List<ReaderToolbarButton> get beside => [
    for (final slot in _besideSlots) buttons[slot]!,
  ];

  List<int> get _besideSlots => [
    for (final slot in buttons.keys.toList()..sort())
      if (seekBar == null || !buttons[slot]!.changesChapter) slot,
  ];

  /// Moves [button] to [index] of [beside]. The same slots stay taken.
  ReaderToolbarLayout moveBeside(ReaderToolbarButton button, int index) {
    final order = beside;
    if (!order.remove(button)) return this;
    order.insert(index, button);
    return ReaderToolbarLayout({
      ...buttons,
      for (final (at, slot) in _besideSlots.indexed) slot: order[at],
    }, seekBar: seekBar);
  }

  /// Puts [button] at the end of [beside], in the slot after the last one
  /// that is taken if it is free.
  ReaderToolbarLayout addBeside(ReaderToolbarButton button) {
    final free = freeSlots;
    if (free.isEmpty || contains(button)) return this;
    final last = _besideSlots.lastOrNull ?? -1;
    final next = place(
      button,
      free.firstWhere((slot) => slot > last, orElse: () => free.first),
    );
    return next.moveBeside(button, next.beside.length - 1);
  }

  /// Puts the seek bar on these slots. Buttons there move to the slots it
  /// left, then to the nearest free one; without room for them nothing changes.
  ReaderToolbarLayout placeSeekBar(int start, int length) {
    if (!_seekBarFits(start, length)) return this;
    final bar = (start: start, length: length);
    final next = {...buttons}..removeWhere((slot, _) => _covers(bar, slot));
    for (final MapEntry(key: from, value: button) in buttons.entries) {
      if (!_covers(bar, from)) continue;
      int cost(int slot) =>
          (seekBar != null && _covers(seekBar!, slot) ? 0 : 100) +
          (rowOf(slot) == rowOf(from) ? 0 : 10) +
          (slot % kReaderToolbarColumns - from % kReaderToolbarColumns).abs();
      final free = [
        for (var slot = 0; slot < kReaderToolbarSlots; slot++)
          if (!next.containsKey(slot) && !_covers(bar, slot)) slot,
      ]..sort((a, b) => cost(a).compareTo(cost(b)));
      if (free.isEmpty) return this;
      next[free.first] = button;
    }
    return ReaderToolbarLayout(next, seekBar: bar);
  }

  /// Puts a removed seek bar back on the free slots around [slot], or on the
  /// first that are enough for it.
  ReaderToolbarLayout? addSeekBar([int? slot]) {
    if (seekBar != null) return null;
    for (final at in [?slot, ...freeSlots]) {
      if (!isFree(at)) continue;
      final rowStart = rowOf(at) * kReaderToolbarColumns;
      var (start, end) = (at, at);
      while (start > rowStart && isFree(start - 1)) {
        start--;
      }
      while (end < rowStart + kReaderToolbarColumns - 1 && isFree(end + 1)) {
        end++;
      }
      final length = end - start + 1;
      if (length >= kReaderToolbarMinSeekBar) {
        return placeSeekBar(start, length);
      }
    }
    return null;
  }

  static double _step(double width) =>
      (width - kReaderToolbarButtonSize) / (kReaderToolbarColumns - 1);

  /// Left edge of [slot] on a toolbar of this [width].
  double leftOf(int slot, double width) {
    if (even && !rowHasSeekBar(rowOf(slot)) && buttons.containsKey(slot)) {
      final row = [
        for (final key in buttons.keys)
          if (rowOf(key) == rowOf(slot)) key,
      ]..sort();
      final gap =
          (width - row.length * kReaderToolbarButtonSize) / (row.length + 1);
      return gap + row.indexOf(slot) * (gap + kReaderToolbarButtonSize);
    }
    return slot % kReaderToolbarColumns * _step(width);
  }

  /// Where something [wanted] wide fits in the middle of the free stretch
  /// between two buttons of [row], or null where none is wide enough.
  double? roomBetween(int row, double width, double wanted) {
    final edges = [
      for (final slot in buttons.keys)
        if (rowOf(slot) == row) leftOf(slot, width),
    ]..sort();
    double? left;
    var widest = wanted;
    for (final (index, edge) in edges.indexed.skip(1)) {
      final start = edges[index - 1] + kReaderToolbarButtonSize;
      if (edge - start < widest) continue;
      widest = edge - start;
      left = start + (widest - wanted) / 2;
    }
    return left;
  }

  /// Left edge and width of the seek bar, which reaches to its neighbours.
  ({double left, double width}) seekBarSpan(double width) {
    final (:start, :length) = seekBar!;
    final first = start % kReaderToolbarColumns;
    final last = first + length - 1;
    final left = first == 0
        ? 0.0
        : (first - 1) * _step(width) + kReaderToolbarButtonSize + 4;
    final right = last == kReaderToolbarColumns - 1
        ? width
        : (last + 1) * _step(width) - 4;
    return (left: left, width: right - left);
  }

  @override
  bool operator ==(Object other) =>
      other is ReaderToolbarLayout &&
      other.even == even &&
      listEquals(other.names, names);

  @override
  int get hashCode => Object.hash(even, Object.hashAll(names));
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

/// Changes to the Custom toolbar that are not saved yet.
@riverpod
class ReaderToolbarDraft extends _$ReaderToolbarDraft {
  @override
  ReaderToolbarLayout? build() => null;

  void edit(ReaderToolbarLayout layout) =>
      state = layout == ref.read(customReaderToolbarProvider) ? null : layout;

  void save() {
    final draft = state;
    if (draft == null) return;
    ref.read(readerToolbarButtonNamesProvider.notifier).save(draft);
    state = null;
  }
}

/// The Classic toolbar. The full-width bar on devices without Liquid Glass has
/// no other place for the quick actions, so it carries them too. Translation
/// joins where the device can translate, next to Settings; Sharpen moves one
/// slot in for it. On the full-width bar Sharpen takes a slot only where one
/// is free.
ReaderToolbarLayout classicReaderToolbar({
  required bool floating,
  required bool paged,
  required bool doublePages,
  bool translation = false,
}) {
  final sharpen = ReaderToolbarButton.sharpen.availableWith(
    translation: translation,
  );
  if (floating) {
    final buttons = {
      ...ReaderToolbarLayout.standard.buttons,
      if (sharpen) (translation ? 3 : 4): ReaderToolbarButton.sharpen,
      if (translation) 4: ReaderToolbarButton.translation,
    };
    return ReaderToolbarLayout(
      buttons,
      seekBar: ReaderToolbarLayout.standard.seekBar,
    );
  }
  final buttons = {
    0: ReaderToolbarButton.previousChapter,
    5: ReaderToolbarButton.nextChapter,
    6: ReaderToolbarButton.chapters,
    7: ReaderToolbarButton.readingMode,
    8: ReaderToolbarButton.cropBorders,
    if (paged) 9: ReaderToolbarButton.pageLayout,
    if (doublePages)
      10: ReaderToolbarButton.offsetPages
    else if (translation)
      10: ReaderToolbarButton.translation,
    11: ReaderToolbarButton.settings,
  };
  if (sharpen) {
    final free = [9, 10].where((slot) => !buttons.containsKey(slot));
    if (free.isNotEmpty) buttons[free.first] = ReaderToolbarButton.sharpen;
  }
  return ReaderToolbarLayout(
    buttons,
    seekBar: (start: 1, length: 4),
    even: true,
  );
}
