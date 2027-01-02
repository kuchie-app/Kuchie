import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/motion/reduce_motion.dart';
import '../../../../../../utils/theme/brand.dart';
import '../../../../../../utils/theme/reader_overlay_colors.dart';
import '../../../../../../widgets/app_bottom_sheet.dart';
import '../../../../../../widgets/ios/apple_glass_capability.dart';
import '../../../../../../widgets/ios/apple_glass_toolbar.dart';
import '../../../../../../widgets/ios/side_bar.dart';
import '../../../../../../widgets/ios/side_fold.dart';
import '../../../../../local_collection/presentation/local_ui.dart';
import '../../../../../manga_book/presentation/reader/widgets/brand_page_seekbar.dart';
import '../../../../../manga_book/presentation/reader/widgets/chrome/apple_glass_reader_slider.dart';
import 'reader_toolbar_prefs.dart';

part 'reader_toolbar_side_preview.dart';

const kReaderToolbarSeekBarIcon = FluentIcons.options_24_regular;

/// The toolbar as the reader draws it over a page: Liquid Glass where the app
/// uses that, the full-width bar elsewhere. With [onChanged] its buttons can be
/// dragged anywhere on it and removed, and its empty slots filled.
class ReaderToolbarPreview extends StatelessWidget {
  const ReaderToolbarPreview({
    super.key,
    required this.layout,
    this.onChanged,
    this.translation = false,
  });

  final ReaderToolbarLayout layout;

  /// Whether the Translation button can be added on this device.
  final bool translation;
  final ValueChanged<ReaderToolbarLayout>? onChanged;

  /// Where the reader has its buttons beside the page: the strip of an iPhone
  /// Duo. Null on any other device, and on a Duo held upright.
  static SideBar? sideBarOf(BuildContext context) =>
      appleGlassEnabled(context) ? SideBar.maybeOf(context) : null;

  @override
  Widget build(BuildContext context) => switch (sideBarOf(context)) {
    final bar? => _SidePreview(
      bar: bar,
      layout: layout,
      translation: translation,
      onChanged: onChanged,
    ),
    null => _ToolbarBoard(
      layout: layout,
      translation: translation,
      onChanged: onChanged,
    ),
  };
}

/// Asks for something to add to [layout], and answers with the new toolbar.
Future<ReaderToolbarLayout?> _pickToolbarItem(
  BuildContext context, {
  required ReaderToolbarLayout layout,
  required bool translation,
  required ReaderToolbarLayout? withSeekBar,
  required ReaderToolbarLayout Function(ReaderToolbarButton) withButton,
}) => showAppBottomSheet<ReaderToolbarLayout>(
  context: context,
  builder: (sheet) => SafeArea(
    top: false,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxHeight: sheet.height * .6),
      child: ListView(
        shrinkWrap: true,
        children: [
          if (withSeekBar != null)
            ListTile(
              leading: const Icon(kReaderToolbarSeekBarIcon),
              title: Text(sheet.l10n.readerToolbarSeekBar),
              onTap: () => Navigator.pop(sheet, withSeekBar),
            ),
          for (final button in ReaderToolbarButton.values)
            if (!layout.contains(button) &&
                button.availableWith(translation: translation))
              ListTile(
                leading: Icon(button.icon),
                title: Text(button.toLocale(sheet)),
                onTap: () => Navigator.pop(sheet, withButton(button)),
              ),
        ],
      ),
    ),
  ),
);

/// The toolbar's two rows, below the page.
class _ToolbarBoard extends StatefulWidget {
  const _ToolbarBoard({
    required this.layout,
    required this.translation,
    this.onChanged,
  });

  final ReaderToolbarLayout layout;
  final bool translation;
  final ValueChanged<ReaderToolbarLayout>? onChanged;

  @override
  State<_ToolbarBoard> createState() => _ToolbarBoardState();
}

class _ToolbarBoardState extends State<_ToolbarBoard> {
  static const _size = kReaderToolbarButtonSize;

  /// Room for the remove badges, which stick out of their buttons.
  static const _edge = 10.0;
  static const _gap = 12.0;

  final _board = GlobalKey();

  /// The button being dragged, or [_seekBar].
  Object? _dragged;
  static const _seekBar = 'seekBar';

  /// Centre of the dragged button.
  Offset _finger = Offset.zero;

  /// Slots between the start of the seek bar and where it is held.
  int _grip = 0;

  /// The toolbar if what is dragged were dropped now.
  ReaderToolbarLayout? _draft;

  double _width = 0;

  double _topOf(int slot) =>
      _edge + ReaderToolbarLayout.rowOf(slot) * (_size + _gap);

  Offset _toBoard(Offset global) =>
      (_board.currentContext!.findRenderObject()! as RenderBox).globalToLocal(
        global,
      );

  int _columnAt(Offset finger) =>
      ((finger.dx - _edge - _size / 2) /
              ((_width - _size) / (kReaderToolbarColumns - 1)))
          .round()
          .clamp(0, kReaderToolbarColumns - 1);

  int _slotAt(Offset finger) =>
      (finger.dy < _edge + _size + _gap / 2 ? 0 : kReaderToolbarColumns) +
      _columnAt(finger);

  void _show(Offset finger, ReaderToolbarLayout next) {
    if (next != (_draft ?? widget.layout)) HapticFeedback.selectionClick();
    setState(() {
      _finger = finger;
      _draft = next;
    });
  }

  void _dragTo(Offset global) {
    final finger = _toBoard(global);
    final slot = _slotAt(finger);
    final layout = widget.layout;
    if (_dragged case final ReaderToolbarButton button) {
      _show(finger, layout.place(button, slot));
    } else if (layout.seekBar case (:final length, start: _)) {
      final column = (slot % kReaderToolbarColumns - _grip).clamp(
        0,
        kReaderToolbarColumns - length,
      );
      final row = ReaderToolbarLayout.rowOf(slot) * kReaderToolbarColumns;
      _show(finger, layout.placeSeekBar(row + column, length));
    }
  }

  /// How far the finger that resizes the seek bar sits from the middle of the
  /// end slot it holds; the badges are on the bar's corners, not its slots.
  double _resizeGrip = 0;

  void _startResize(Offset global, {required bool fromStart}) {
    final (:start, :length) = widget.layout.seekBar!;
    final end = fromStart ? start : start + length - 1;
    final middle = _edge + widget.layout.leftOf(end, _width) + _size / 2;
    _resizeGrip = _toBoard(global).dx - middle;
  }

  void _resize(Offset global, {required bool fromStart}) {
    final (:start, :length) = widget.layout.seekBar!;
    final row = ReaderToolbarLayout.rowOf(start) * kReaderToolbarColumns;
    final finger = _toBoard(global) - Offset(_resizeGrip, 0);
    final slot = row + _columnAt(finger);
    final last = start + length - 1;
    final first = fromStart
        ? slot.clamp(row, last - kReaderToolbarMinSeekBar + 1)
        : start;
    final end = fromStart
        ? last
        : slot.clamp(
            start + kReaderToolbarMinSeekBar - 1,
            row + kReaderToolbarColumns - 1,
          );
    _show(finger, widget.layout.placeSeekBar(first, end - first + 1));
  }

  void _drop() {
    final draft = _draft;
    if (draft != null && draft != widget.layout) widget.onChanged?.call(draft);
    setState(() {
      _dragged = null;
      _draft = null;
    });
  }

  Future<void> _fill(int slot) async {
    final layout = widget.layout;
    final next = await _pickToolbarItem(
      context,
      layout: layout,
      translation: widget.translation,
      withSeekBar: layout.addSeekBar(slot),
      withButton: (button) => layout.place(button, slot),
    );
    if (next != null && mounted) widget.onChanged?.call(next);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: ReaderOverlayColors.toolbarPreviewPage,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 10, 6, 16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth.clamp(
              kReaderToolbarColumns * (_size + 4) + 2 * _edge,
              420.0,
            );
            _width = width - 2 * _edge;
            return FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(
                width: width,
                height: 2 * _size + _gap + _edge,
                child: _buildBoard(context),
              ),
            );
          },
        ),
      ),
    ),
  );

  Widget _buildBoard(BuildContext context) {
    final glass = appleGlassEnabled(context);
    final editable = widget.onChanged != null;
    final layout = _draft ?? widget.layout;
    final slide = context.reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 180);

    Widget draggable(Object what, Widget child) => _HoldToDrag(
      onGrab: (global) {
        _dragged = what;
        if (widget.layout.seekBar case final bar?) {
          _grip =
              _columnAt(_toBoard(global)) - bar.start % kReaderToolbarColumns;
        }
        HapticFeedback.mediumImpact();
        _dragTo(global);
      },
      onMove: _dragTo,
      onDrop: () {
        if (_dragged == what) _drop();
      },
      child: child,
    );

    Widget place(int slot, ReaderToolbarButton button) {
      final held = button == _dragged;
      final at = held
          ? _finger - const Offset(_size / 2, _size / 2)
          : Offset(_edge + layout.leftOf(slot, _width), _topOf(slot));
      final face = IgnorePointer(
        child: ExcludeSemantics(
          child: _Face(button: button, glass: glass),
        ),
      );
      return AnimatedPositioned(
        key: ValueKey(button),
        duration: held ? Duration.zero : slide,
        curve: Curves.easeOutCubic,
        left: at.dx,
        top: at.dy,
        width: _size,
        height: _size,
        child: !editable
            ? face
            : Semantics(
                container: true,
                label: button.toLocale(context),
                customSemanticsActions: _moves(context, slot, button),
                child: draggable(button, face),
              ),
      );
    }

    Widget badge(double right, int slot, ReaderToolbarLayout next, Object of) =>
        Positioned(
          key: ValueKey(('remove', of)),
          left: right - 22,
          top: _topOf(slot) - _edge,
          width: 32,
          height: 32,
          child: _RemoveBadge(onTap: () => widget.onChanged!(next)),
        );

    final buttons = layout.buttons.entries.toList();
    // The held button is drawn over the others.
    final held = buttons.where((entry) => entry.value == _dragged).toList();
    buttons
      ..removeWhere((entry) => entry.value == _dragged)
      ..addAll(held);
    final lastRow = layout.rowIsEmpty(1) ? 0 : 1;
    final span = layout.seekBar == null ? null : layout.seekBarSpan(_width);
    final seekSlot = layout.seekBar?.start ?? 0;

    // A grip on each end of the seek bar, halfway up: drag it sideways to
    // make the bar longer or shorter.
    Widget resizer(({double left, double width}) span, {required bool start}) =>
        AnimatedPositioned(
          key: ValueKey(('resize', start)),
          duration: slide,
          curve: Curves.easeOutCubic,
          left: _edge + span.left + (start ? -16 : span.width - 16),
          top: _topOf(seekSlot) + _edge,
          width: 32,
          height: _size - _edge,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onHorizontalDragDown: (details) =>
                _startResize(details.globalPosition, fromStart: start),
            onHorizontalDragUpdate: (details) =>
                _resize(details.globalPosition, fromStart: start),
            onHorizontalDragEnd: (_) => _drop(),
            onHorizontalDragCancel: _drop,
            child: const Align(alignment: Alignment(0, -.4), child: _Grip()),
          ),
        );

    return Stack(
      key: _board,
      clipBehavior: Clip.none,
      children: [
        if (!glass &&
            !layout.rowIsEmpty(lastRow) &&
            !layout.rowHasSeekBar(lastRow))
          Positioned(
            left: 0,
            right: 0,
            top: _topOf(lastRow * kReaderToolbarColumns),
            height: _size,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: readerNavSurface(context.theme.colorScheme),
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        if (editable)
          for (final slot in layout.freeSlots)
            Positioned(
              key: ValueKey(('free', slot)),
              left: _edge + layout.leftOf(slot, _width),
              top: _topOf(slot),
              width: _size,
              height: _size,
              child: _EmptySlot(onTap: () => _fill(slot)),
            ),
        if (span != null)
          AnimatedPositioned(
            key: const ValueKey(_seekBar),
            duration: slide,
            curve: Curves.easeOutCubic,
            left: _edge + span.left,
            width: span.width,
            top: _topOf(seekSlot),
            height: _size,
            child: Stack(
              children: [
                Positioned.fill(
                  child: IgnorePointer(
                    child: ExcludeSemantics(
                      child: Center(child: _PreviewSlider(glass: glass)),
                    ),
                  ),
                ),
                if (editable)
                  Positioned.fill(
                    child: Semantics(
                      container: true,
                      label: context.l10n.readerToolbarSeekBar,
                      customSemanticsActions: _seekBarMoves(context),
                      child: draggable(_seekBar, const SizedBox.expand()),
                    ),
                  ),
              ],
            ),
          ),
        for (final MapEntry(key: slot, value: button) in buttons)
          place(slot, button),
        // Kept while the bar itself is resized, so the drag goes on.
        if (editable && span != null && _dragged == null) ...[
          resizer(span, start: true),
          resizer(span, start: false),
        ],
        if (editable && _draft == null) ...[
          if (span != null)
            badge(
              _edge + span.left + span.width,
              seekSlot,
              layout.removeSeekBar(),
              _seekBar,
            ),
          for (final MapEntry(key: slot, value: button) in buttons)
            badge(
              _edge + layout.leftOf(slot, _width) + _size,
              slot,
              layout.remove(button),
              button,
            ),
        ],
      ],
    );
  }

  /// The same moves for people who do not drag.
  Map<CustomSemanticsAction, VoidCallback> _moves(
    BuildContext context,
    int slot,
    ReaderToolbarButton button,
  ) => _actions(
    context,
    slot,
    last: slot,
    moved: (to) => widget.layout.place(button, to),
  );

  Map<CustomSemanticsAction, VoidCallback> _seekBarMoves(BuildContext context) {
    final (:start, :length) = widget.layout.seekBar!;
    return _actions(
      context,
      start,
      last: start + length - 1,
      moved: (to) => widget.layout.placeSeekBar(to, length),
    );
  }

  Map<CustomSemanticsAction, VoidCallback> _actions(
    BuildContext context,
    int slot, {
    required int last,
    required ReaderToolbarLayout Function(int slot) moved,
  }) {
    final l10n = WidgetsLocalizations.of(context);
    return {
      for (final (label, to, possible) in [
        (l10n.reorderItemLeft, slot - 1, slot % kReaderToolbarColumns > 0),
        (
          l10n.reorderItemRight,
          slot + 1,
          last % kReaderToolbarColumns < kReaderToolbarColumns - 1,
        ),
        (
          l10n.reorderItemUp,
          slot - kReaderToolbarColumns,
          slot >= kReaderToolbarColumns,
        ),
        (
          l10n.reorderItemDown,
          slot + kReaderToolbarColumns,
          slot < kReaderToolbarColumns,
        ),
      ])
        if (possible && moved(to) != widget.layout)
          CustomSemanticsAction(label: label): () =>
              widget.onChanged!(moved(to)),
    };
  }
}

/// Hold [child] for a moment to drag it, short enough to feel at once yet long
/// enough to scroll the page from here.
class _HoldToDrag extends StatelessWidget {
  const _HoldToDrag({
    required this.onGrab,
    required this.onMove,
    required this.onDrop,
    required this.child,
  });

  final ValueChanged<Offset> onGrab;
  final ValueChanged<Offset> onMove;
  final VoidCallback onDrop;
  final Widget child;

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    behavior: HitTestBehavior.opaque,
    excludeFromSemantics: true,
    gestures: {
      LongPressGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
            () => LongPressGestureRecognizer(
              duration: const Duration(milliseconds: 150),
            ),
            (recognizer) => recognizer
              ..onLongPressStart = ((details) => onGrab(details.globalPosition))
              ..onLongPressMoveUpdate = ((details) =>
                  onMove(details.globalPosition))
              ..onLongPressEnd = ((_) => onDrop())
              ..onLongPressCancel = onDrop,
          ),
    },
    child: child,
  );
}

/// The page slider as the reader draws it.
class _PreviewSlider extends StatelessWidget {
  const _PreviewSlider({required this.glass});

  final bool glass;

  @override
  Widget build(BuildContext context) => glass
      ? AppleGlassReaderSlider(
          currentIndex: 2,
          pageCount: 12,
          reversed: false,
          shade: ReaderOverlayColors.glassShade,
          onChanged: (_) {},
          fallback: const SizedBox.shrink(),
        )
      : BrandPageSeekBar(
          currentValue: 2,
          maxValue: 12,
          onChanged: (_) {},
          capsuleColor: readerNavSurface(context.theme.colorScheme),
        );
}

/// A dashed circle that offers what can go there.
class _EmptySlot extends StatelessWidget {
  const _EmptySlot({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: context.l10n.add,
    onTap: onTap,
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: const CustomPaint(
        painter: _DashedCircle(),
        child: Icon(
          Icons.add_rounded,
          size: 22,
          color: ReaderOverlayColors.glassShade,
        ),
      ),
    ),
  );
}

class _DashedCircle extends CustomPainter {
  const _DashedCircle();

  @override
  void paint(Canvas canvas, Size size) {
    const dashes = 16;
    const turn = 2 * 3.1415926535 / dashes;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = ReaderOverlayColors.glassShade;
    final circle = (Offset.zero & size).deflate(1);
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(circle, i * turn, turn * .55, false, paint);
    }
  }

  @override
  bool shouldRepaint(_DashedCircle oldDelegate) => false;
}

class _Face extends StatelessWidget {
  const _Face({required this.button, required this.glass});

  final ReaderToolbarButton button;
  final bool glass;

  @override
  Widget build(BuildContext context) => glass
      ? AppleGlassToolbarButton(
          id: 'preview-${button.name}',
          symbol: button.symbol,
          label: button.toLocale(context),
          dark: true,
          shade: ReaderOverlayColors.glassShade,
          fallbackIcon: button.icon,
          onPressed: () {},
        )
      : Material(
          color: readerNavSurface(context.theme.colorScheme),
          shape: const CircleBorder(),
          child: Icon(button.icon),
        );
}

/// The handle on an end of the seek bar.
class _Grip extends StatelessWidget {
  const _Grip();

  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: ShapeDecoration(
      color: OnImage.text,
      shape: StadiumBorder(
        side: BorderSide(color: ReaderOverlayColors.toolbarPreviewBadge),
      ),
    ),
    child: SizedBox(width: 10, height: 22),
  );
}

/// Left out of semantics: the list below removes buttons by name.
class _RemoveBadge extends StatelessWidget {
  const _RemoveBadge({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: const _Badge(icon: Icons.remove_rounded),
    ),
  );
}

/// A small dark circle on a corner of the board's items.
class _Badge extends StatelessWidget {
  const _Badge({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) => Center(
    child: DecoratedBox(
      decoration: const ShapeDecoration(
        color: ReaderOverlayColors.toolbarPreviewBadge,
        shape: CircleBorder(),
      ),
      child: Icon(icon, size: 20, color: OnImage.text),
    ),
  );
}
