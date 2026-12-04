import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/motion/reduce_motion.dart';
import '../../../../../../utils/theme/brand.dart';
import '../../../../../../utils/theme/reader_overlay_colors.dart';
import '../../../../../../widgets/ios/apple_glass_capability.dart';
import '../../../../../../widgets/ios/apple_glass_toolbar.dart';
import '../../../../../manga_book/presentation/reader/widgets/brand_page_seekbar.dart';
import '../../../../../manga_book/presentation/reader/widgets/chrome/apple_glass_reader_slider.dart';
import 'reader_toolbar_prefs.dart';

/// The toolbar as the reader draws it over a page: Liquid Glass where the app
/// uses that, the full-width bar elsewhere. With [onChanged] its buttons can be
/// dragged anywhere on it and removed.
class ReaderToolbarPreview extends StatefulWidget {
  const ReaderToolbarPreview({super.key, required this.layout, this.onChanged});

  final ReaderToolbarLayout layout;
  final ValueChanged<ReaderToolbarLayout>? onChanged;

  @override
  State<ReaderToolbarPreview> createState() => _ReaderToolbarPreviewState();
}

class _ReaderToolbarPreviewState extends State<ReaderToolbarPreview> {
  static const _size = 48.0;

  /// Room for the remove badges, which stick out of their buttons.
  static const _edge = 10.0;
  static const _gap = 6.0;

  final _board = GlobalKey();
  ReaderToolbarButton? _dragged;

  /// Centre of the dragged button.
  Offset _finger = Offset.zero;

  /// The toolbar if the button were dropped now.
  ReaderToolbarLayout? _draft;

  Offset _toBoard(Offset global) =>
      (_board.currentContext!.findRenderObject()! as RenderBox).globalToLocal(
        global,
      );

  void _drop() {
    final draft = _draft;
    if (draft != null && draft != widget.layout) widget.onChanged?.call(draft);
    setState(() {
      _dragged = null;
      _draft = null;
    });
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
          builder: (context, constraints) => FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(
              width: constraints.maxWidth.clamp(
                kReaderToolbarCapacity * _size + 2 * _edge,
                420,
              ),
              height: 2 * _size + _gap + _edge,
              child: _buildBoard(context),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _buildBoard(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final glass = supportsAppleGlass(context);
      final width = constraints.maxWidth - 2 * _edge;
      final editable = widget.onChanged != null;
      final layout = _draft ?? widget.layout;
      const lower = _edge + _size + _gap;
      final rowTop = glass ? _edge : lower;
      final seekTop = glass ? lower : _edge;

      double slot(int index, int count) =>
          _edge +
          (glass
              ? count == 1
                    ? width - _size
                    : index * (width - _size) / (count - 1)
              : (index + 1) * (width - count * _size) / (count + 1) +
                    index * _size);

      Offset positionOf(ReaderToolbarButton button) => button == layout.start
          ? Offset(_edge, seekTop)
          : button == layout.end
          ? Offset(_edge + width - _size, seekTop)
          : Offset(slot(layout.row.indexOf(button), layout.row.length), rowTop);

      void drag(Offset global) {
        final button = _dragged!;
        final finger = _toBoard(global);
        final original = widget.layout;
        final ReaderToolbarLayout next;
        final onRow =
            (finger.dy - rowTop - _size / 2).abs() <
            (finger.dy - seekTop - _size / 2).abs();
        if (onRow) {
          final inRow = original.row.contains(button);
          final count = inRow || original.row.length >= kReaderToolbarCapacity
              ? original.row.length
              : original.row.length + 1;
          var nearest = 0;
          for (var i = 1; i < count; i++) {
            final here = (slot(i, count) + _size / 2 - finger.dx).abs();
            final best = (slot(nearest, count) + _size / 2 - finger.dx).abs();
            if (here < best) nearest = i;
          }
          next = original.move(button, ReaderToolbarPlace.row, nearest);
        } else {
          next = original.move(
            button,
            finger.dx < constraints.maxWidth / 2
                ? ReaderToolbarPlace.start
                : ReaderToolbarPlace.end,
          );
        }
        if (next != layout) HapticFeedback.selectionClick();
        setState(() {
          _finger = finger;
          _draft = next;
        });
      }

      Widget place(ReaderToolbarButton button) {
        final held = button == _dragged;
        final at = held
            ? _finger - const Offset(_size / 2, _size / 2)
            : positionOf(button);
        final face = IgnorePointer(
          child: ExcludeSemantics(
            child: _Face(button: button, glass: glass),
          ),
        );
        return AnimatedPositioned(
          key: ValueKey(button),
          duration: held || context.reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 180),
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
                  customSemanticsActions: _moves(context, button),
                  child: RawGestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    gestures: {
                      // Short, yet long enough to scroll the page from here.
                      LongPressGestureRecognizer:
                          GestureRecognizerFactoryWithHandlers<
                            LongPressGestureRecognizer
                          >(
                            () => LongPressGestureRecognizer(
                              duration: const Duration(milliseconds: 150),
                            ),
                            (recognizer) => recognizer
                              ..onLongPressStart = (details) {
                                _dragged = button;
                                HapticFeedback.mediumImpact();
                                drag(details.globalPosition);
                              }
                              ..onLongPressMoveUpdate = ((details) =>
                                  drag(details.globalPosition))
                              ..onLongPressEnd = ((_) => _drop())
                              ..onLongPressCancel = (() {
                                if (_dragged == button) _drop();
                              }),
                          ),
                    },
                    child: face,
                  ),
                ),
        );
      }

      final buttons = [?layout.start, ...layout.row, ?layout.end];
      // The held button is drawn over the others.
      if (_dragged case final held?) {
        buttons
          ..remove(held)
          ..add(held);
      }
      return Stack(
        key: _board,
        clipBehavior: Clip.none,
        children: [
          if (!glass && layout.row.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              top: rowTop,
              height: _size,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: readerNavSurface(context.theme.colorScheme),
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          AnimatedPositioned(
            duration: context.reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            left: _edge + (layout.start == null ? 0 : _size + 4),
            right: _edge + (layout.end == null ? 0 : _size + 4),
            top: seekTop,
            height: _size,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: Center(
                  child: glass
                      ? AppleGlassReaderSlider(
                          currentIndex: 2,
                          pageCount: 12,
                          reversed: false,
                          shade: ReaderOverlayColors.toolbarPreviewGlass,
                          onChanged: (_) {},
                          fallback: const SizedBox.shrink(),
                        )
                      : BrandPageSeekBar(
                          currentValue: 2,
                          maxValue: 12,
                          onChanged: (_) {},
                          capsuleColor: readerNavSurface(
                            context.theme.colorScheme,
                          ),
                        ),
                ),
              ),
            ),
          ),
          for (final button in buttons) place(button),
          if (editable && _dragged == null)
            for (final button in buttons)
              if (button != ReaderToolbarButton.settings)
                Positioned(
                  key: ValueKey(('remove', button)),
                  left: positionOf(button).dx + _size - 22,
                  top: positionOf(button).dy - _edge,
                  width: 32,
                  height: 32,
                  child: _RemoveBadge(
                    onTap: () =>
                        widget.onChanged!(widget.layout.remove(button)),
                  ),
                ),
        ],
      );
    },
  );

  /// The same moves for people who do not drag.
  Map<CustomSemanticsAction, VoidCallback> _moves(
    BuildContext context,
    ReaderToolbarButton button,
  ) {
    final layout = widget.layout;
    final l10n = WidgetsLocalizations.of(context);
    final index = layout.row.indexOf(button);
    VoidCallback to(ReaderToolbarPlace place, [int index = 0]) =>
        () => widget.onChanged!(layout.move(button, place, index));
    return {
      if (index > 0)
        CustomSemanticsAction(label: l10n.reorderItemLeft): to(
          ReaderToolbarPlace.row,
          index - 1,
        ),
      if (index >= 0 && index < layout.row.length - 1)
        CustomSemanticsAction(label: l10n.reorderItemRight): to(
          ReaderToolbarPlace.row,
          index + 1,
        ),
      if (index >= 0)
        CustomSemanticsAction(label: l10n.reorderItemDown): to(
          index * 2 < layout.row.length
              ? ReaderToolbarPlace.start
              : ReaderToolbarPlace.end,
        ),
      if (index < 0)
        CustomSemanticsAction(label: l10n.reorderItemUp): to(
          ReaderToolbarPlace.row,
          button == layout.start ? 0 : layout.row.length,
        ),
    };
  }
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
          shade: ReaderOverlayColors.toolbarPreviewGlass,
          fallbackIcon: button.icon,
          onPressed: () {},
        )
      : Material(
          color: readerNavSurface(context.theme.colorScheme),
          shape: const CircleBorder(),
          child: Icon(button.icon),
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
      child: const Center(
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: ReaderOverlayColors.toolbarPreviewBadge,
            shape: CircleBorder(),
          ),
          child: Icon(Icons.remove_rounded, size: 20, color: OnImage.text),
        ),
      ),
    ),
  );
}
