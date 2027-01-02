part of 'reader_toolbar_preview.dart';

/// The toolbar on an iPhone Duo, where the reader has its buttons beside the
/// page: one below the other, those without room in the "…" menu, and the page
/// slider below the page. Only their order counts here; the rows and gaps of
/// the board are for the Duo held upright, and for other devices.
class _SidePreview extends StatefulWidget {
  const _SidePreview({
    required this.bar,
    required this.layout,
    required this.translation,
    this.onChanged,
  });

  final SideBar bar;
  final ReaderToolbarLayout layout;
  final bool translation;
  final ValueChanged<ReaderToolbarLayout>? onChanged;

  @override
  State<_SidePreview> createState() => _SidePreviewState();
}

class _SidePreviewState extends State<_SidePreview> {
  static const _size = kReaderToolbarButtonSize;

  /// The line above the buttons that go in the "…" menu.
  static const _foldHeight = 36.0;

  /// Next to a button, for the badge that removes it.
  static const _badgeWidth = 40.0;

  final _column = GlobalKey();
  ReaderToolbarButton? _dragged;
  Offset _finger = Offset.zero;

  /// The toolbar if what is dragged were dropped now.
  ReaderToolbarLayout? _draft;
  EdgeDraggingAutoScroller? _scroller;

  /// The buttons that stay beside the page, below Back and "…".
  int get _room => SideFold.fitting(
    MediaQuery.sizeOf(context).height - widget.bar.top - widget.bar.bottom,
    above: 2,
  );

  double _topOf(int index) => index * _size + (index < _room ? 0 : _foldHeight);

  double _fingerInColumn() =>
      (_column.currentContext!.findRenderObject()! as RenderBox)
          .globalToLocal(_finger)
          .dy;

  void _grab(ReaderToolbarButton button, Offset global) {
    _dragged = button;
    _scroller = EdgeDraggingAutoScroller(
      Scrollable.of(context),
      onScrollViewScrolled: () {
        if (_dragged != null) _dragTo(_finger);
      },
      velocityScalar: 20,
    );
    HapticFeedback.mediumImpact();
    _dragTo(global);
  }

  void _dragTo(Offset global) {
    _finger = global;
    final layout = widget.layout;
    final y = _fingerInColumn();
    var index = layout.beside.length - 1;
    while (index > 0 && y < _topOf(index)) {
      index--;
    }
    final next = layout.moveBeside(_dragged!, index);
    if (next != (_draft ?? layout)) HapticFeedback.selectionClick();
    setState(() => _draft = next);
    _scroller?.startAutoScrollIfNecessary(
      Rect.fromCenter(center: global, width: _size, height: 2 * _size),
    );
  }

  void _drop() {
    _scroller?.stopAutoScroll();
    _scroller = null;
    final draft = _draft;
    if (draft != null && draft != widget.layout) widget.onChanged?.call(draft);
    setState(() {
      _dragged = null;
      _draft = null;
    });
  }

  @override
  void dispose() {
    _scroller?.stopAutoScroll();
    super.dispose();
  }

  Future<void> _add() async {
    final layout = widget.layout;
    final next = await _pickToolbarItem(
      context,
      layout: layout,
      translation: widget.translation,
      withSeekBar: layout.addSeekBar(),
      withButton: layout.addBeside,
    );
    if (next != null && mounted) widget.onChanged?.call(next);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: ReaderOverlayColors.toolbarPreviewPage,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: _buildPage(context),
          ),
        ),
      ),
    ),
  );

  Widget _buildPage(BuildContext context) {
    final editable = widget.onChanged != null;
    final layout = _draft ?? widget.layout;
    final beside = layout.beside;
    final folds = beside.length > _room;
    final adds = editable && layout.freeSlots.isNotEmpty;
    final height =
        beside.length * _size + (folds ? _foldHeight : 0) + (adds ? _size : 0);
    final slide = context.reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 180);
    final left = widget.bar.left;
    final inner = _size + (editable ? _badgeWidth : 8);

    /// At the strip's side, or next to what is there.
    Widget at({
      required Key key,
      required double top,
      required double width,
      required double height,
      required Widget child,
      double inset = 0,
      Duration duration = Duration.zero,
    }) => AnimatedPositioned(
      key: key,
      duration: duration,
      curve: Curves.easeOutCubic,
      left: left ? inset : null,
      right: left ? null : inset,
      top: top,
      width: width,
      height: height,
      child: child,
    );

    Widget button(int index, ReaderToolbarButton button) {
      final held = button == _dragged;
      final face = IgnorePointer(
        child: ExcludeSemantics(child: _Face(button: button, glass: true)),
      );
      return at(
        key: ValueKey(button),
        duration: held ? Duration.zero : slide,
        top: held ? _fingerInColumn() - _size / 2 : _topOf(index),
        width: _size,
        height: _size,
        child: Semantics(
          container: true,
          label: button.toLocale(context),
          value: index < _room ? null : _inMenu(context),
          customSemanticsActions: editable
              ? _moves(context, index, button)
              : null,
          child: editable
              ? _HoldToDrag(
                  onGrab: (global) => _grab(button, global),
                  onMove: _dragTo,
                  onDrop: () {
                    if (_dragged == button) _drop();
                  },
                  child: face,
                )
              : face,
        ),
      );
    }

    final buttons = beside.indexed.toList();
    // The held button is drawn over the others.
    final held = buttons.where((entry) => entry.$2 == _dragged).toList();
    buttons
      ..removeWhere((entry) => entry.$2 == _dragged)
      ..addAll(held);

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 3 * _size),
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.bottomCenter,
        children: [
          if (layout.seekBar != null)
            Positioned(
              left: left ? inner : 0,
              right: left ? 0 : inner,
              bottom: 0,
              height: _size + _badgeRise,
              child: _seekBarRow(context, layout, editable: editable),
            ),
          SizedBox(
            key: _column,
            height: height,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                if (folds)
                  Positioned(
                    key: const ValueKey('fold'),
                    left: 0,
                    right: 0,
                    top: _room * _size,
                    height: _foldHeight,
                    child: _FoldLine(text: _inMenu(context)),
                  ),
                if (adds)
                  at(
                    key: const ValueKey('add'),
                    duration: slide,
                    top: height - _size,
                    width: _size,
                    height: _size,
                    child: _EmptySlot(onTap: _add),
                  ),
                for (final (index, item) in buttons) button(index, item),
                if (editable && _draft == null)
                  for (final (index, item) in buttons)
                    at(
                      key: ValueKey(('remove', item)),
                      inset: _size,
                      top: _topOf(index) + (_size - 32) / 2,
                      width: 32,
                      height: 32,
                      child: _RemoveBadge(
                        onTap: () => widget.onChanged!(layout.remove(item)),
                      ),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// How far a badge sticks out above the slider's row.
  static const _badgeRise = 10.0;

  /// The slider, with the chapters before and after this one at its ends.
  Widget _seekBarRow(
    BuildContext context,
    ReaderToolbarLayout layout, {
    required bool editable,
  }) {
    Widget item(Widget child, ReaderToolbarLayout without) => Stack(
      fit: StackFit.expand,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: _badgeRise),
          child: IgnorePointer(
            child: ExcludeSemantics(child: Center(child: child)),
          ),
        ),
        if (editable && _draft == null)
          Positioned(
            right: -6,
            top: 0,
            width: 32,
            height: 32,
            child: _RemoveBadge(onTap: () => widget.onChanged!(without)),
          ),
      ],
    );
    Widget? chapter(ReaderToolbarButton button) => layout.contains(button)
        ? SizedBox(
            key: ValueKey(button),
            width: _size,
            child: item(
              SizedBox.square(
                dimension: _size,
                child: _Face(button: button, glass: true),
              ),
              layout.remove(button),
            ),
          )
        : null;
    return Row(
      spacing: 4,
      textDirection: TextDirection.ltr,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?chapter(ReaderToolbarButton.previousChapter),
        Expanded(
          child: item(
            const _PreviewSlider(glass: true),
            layout.removeSeekBar(),
          ),
        ),
        ?chapter(ReaderToolbarButton.nextChapter),
      ],
    );
  }

  /// The same moves for people who do not drag.
  Map<CustomSemanticsAction, VoidCallback> _moves(
    BuildContext context,
    int index,
    ReaderToolbarButton button,
  ) {
    final l10n = WidgetsLocalizations.of(context);
    return {
      for (final (label, to) in [
        (l10n.reorderItemUp, index - 1),
        (l10n.reorderItemDown, index + 1),
      ])
        if (to >= 0 && to < widget.layout.beside.length)
          CustomSemanticsAction(label: label): () =>
              widget.onChanged!(widget.layout.moveBeside(button, to)),
    };
  }

  static String _inMenu(BuildContext context) =>
      localText(context, 'In the “…” menu', 'Di menu “…”');
}

/// Between the buttons beside the page and those in the "…" menu.
class _FoldLine extends StatelessWidget {
  const _FoldLine({required this.text});

  final String text;

  // Each button in the menu says so itself.
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      painter: const _DashedLine(),
      child: Padding(
        // The line shows below the buttons and on the other side.
        padding: const EdgeInsets.symmetric(
          horizontal: kReaderToolbarButtonSize + 8,
        ),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: ColoredBox(
              color: ReaderOverlayColors.toolbarPreviewPage,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  text,
                  style: context.textTheme.bodySmall?.copyWith(
                    color: ReaderOverlayColors.toolbarPreviewBadge,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _DashedLine extends CustomPainter {
  const _DashedLine();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..strokeWidth = 1.5
      ..color = ReaderOverlayColors.glassShade;
    final y = size.height / 2;
    for (var x = 0.0; x < size.width; x += 7) {
      canvas.drawLine(
        Offset(x, y),
        Offset((x + 4).clamp(0, size.width), y),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_DashedLine oldDelegate) => false;
}
