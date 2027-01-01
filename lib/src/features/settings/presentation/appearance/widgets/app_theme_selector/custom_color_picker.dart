// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/app_theme.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/theme/app_theme_builder.dart';
import '../../../../../../utils/theme/brand.dart';
import '../../../../../../utils/theme/custom_color.dart';
import '../../../../../../widgets/app_bottom_sheet.dart';
import '../../../../widgets/settings_group_card/settings_group_card.dart';

/// Picks the Custom theme's colour: by hand, from a code or a ready one. Null
/// when it is closed without saving.
Future<Color?> showCustomColorPicker(BuildContext context, Color color) =>
    showAppBottomSheet<Color>(
      context: context,
      builder: (_) => _CustomColorSheet(color),
    );

class _CustomColorSheet extends StatefulWidget {
  const _CustomColorSheet(this.initial);

  final Color initial;

  @override
  State<_CustomColorSheet> createState() => _CustomColorSheetState();
}

class _CustomColorSheetState extends State<_CustomColorSheet> {
  late var _color = widget.initial;

  // Kept beside the colour: white, black and greys have no hue of their own,
  // and the slider must not jump back to red on them.
  late var _hsv = HSVColor.fromColor(_color);
  late final _code = TextEditingController(text: hexOf(_color));
  final _codeFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _codeFocus.addListener(_onCodeFocus);
  }

  @override
  void dispose() {
    _codeFocus.dispose();
    _code.dispose();
    super.dispose();
  }

  void _onCodeFocus() {
    if (_codeFocus.hasFocus) {
      // The next key or paste takes the place of the whole code.
      _code.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _code.text.length,
      );
    } else {
      _code.text = hexOf(_color);
    }
  }

  void _pick(Color color) {
    final hsv = HSVColor.fromColor(color);
    setState(() {
      _color = color;
      _hsv = hsv.saturation == 0 || hsv.value == 0
          ? hsv.withHue(_hsv.hue)
          : hsv;
    });
    if (!_codeFocus.hasFocus) _code.text = hexOf(color);
  }

  void _slide(HSVColor hsv) {
    _codeFocus.unfocus();
    setState(() {
      _hsv = hsv;
      _color = Color(hsv.toColor().toARGB32());
    });
    _code.text = hexOf(_color);
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AppSheetHeader(title: context.l10n.customColor),
      Flexible(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ExcludeSemantics(
                child: Row(
                  spacing: 12,
                  children: [
                    for (final brightness in Brightness.values.reversed)
                      Expanded(child: _Preview(_color, brightness)),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _codeField(context),
              const SizedBox(height: 14),
              ExcludeSemantics(
                child: _DragArea(
                  onAt: (at) =>
                      _slide(_hsv.withSaturation(at.dx).withValue(1 - at.dy)),
                  child: SizedBox(
                    height: 148,
                    child: CustomPaint(painter: _ShadesPainter(_hsv, _color)),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              _hueSlider(context),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final color in kReadyColors)
                    Flexible(
                      child: _ReadyColor(
                        color,
                        selected: color == _color,
                        onTap: () {
                          _codeFocus.unfocus();
                          _pick(color);
                        },
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      Padding(
        // In line with the sheet's own edges.
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
        child: SettingsPillButton(
          label: context.l10n.save,
          onPressed: () => Navigator.pop(context, _color),
        ),
      ),
    ],
  );

  Widget _codeField(BuildContext context) {
    final colors = context.theme.colorScheme;
    return TextField(
      key: const ValueKey('custom-color-code'),
      controller: _code,
      focusNode: _codeFocus,
      // Letters and digits on one keyboard, without suggestions.
      keyboardType: TextInputType.visiblePassword,
      textCapitalization: TextCapitalization.characters,
      textInputAction: TextInputAction.done,
      autocorrect: false,
      enableSuggestions: false,
      inputFormatters: [_HexFormatter()],
      style: const TextStyle(
        fontSize: 17,
        letterSpacing: .6,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: colors.onSurface.withValues(alpha: .06),
        border: const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
          borderSide: BorderSide.none,
        ),
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
        prefixIconConstraints: const BoxConstraints(),
        prefixIcon: Padding(
          padding: const EdgeInsetsDirectional.only(start: 12, end: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 10,
            children: [
              _Disc(_color, size: 24),
              Text(
                '#',
                style: TextStyle(fontSize: 17, color: colors.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
      onChanged: (text) {
        if (colorOfHex(text) case final color?) _pick(color);
      },
    );
  }

  Widget _hueSlider(BuildContext context) {
    // A grey would stay one on every hue.
    final base = _hsv.saturation == 0 || _hsv.value == 0
        ? HSVColor.fromAHSV(1, _hsv.hue, 1, 1)
        : _hsv;
    HSVColor turned(double by) => base.withHue((_hsv.hue + by).clamp(0, 360));
    String valueOf(HSVColor hsv) => '#${hexOf(hsv.toColor())}';
    return Semantics(
      slider: true,
      label: context.l10n.customColor,
      value: '#${hexOf(_color)}',
      increasedValue: valueOf(turned(10)),
      decreasedValue: valueOf(turned(-10)),
      onIncrease: () => _slide(turned(10)),
      onDecrease: () => _slide(turned(-10)),
      child: _DragArea(
        onAt: (at) => _slide(base.withHue(at.dx * 360)),
        child: SizedBox(
          height: 36,
          child: CustomPaint(painter: _HuePainter(_hsv.hue)),
        ),
      ),
    );
  }
}

class _HexFormatter extends TextInputFormatter {
  static final _other = RegExp('[^0-9A-F]');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final typed = newValue.text.toUpperCase();
    var text = typed.replaceAll(_other, '');
    if (text.length > 8) text = text.substring(0, 8);
    return text.length == typed.length
        ? newValue.copyWith(text: text)
        : TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
          );
  }
}

/// Follows the finger from the first touch, before the sheet or the page
/// behind it takes the drag. [onAt] gets the place as parts of the size.
class _DragArea extends StatelessWidget {
  const _DragArea({required this.onAt, required this.child});

  final ValueChanged<Offset> onAt;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    void tell(PointerEvent event) {
      final size = context.size!;
      onAt(
        Offset(
          (event.localPosition.dx / size.width).clamp(0, 1),
          (event.localPosition.dy / size.height).clamp(0, 1),
        ),
      );
    }

    return RawGestureDetector(
      excludeFromSemantics: true,
      gestures: {
        EagerGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
              EagerGestureRecognizer.new,
              (_) {},
            ),
      },
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: tell,
        onPointerMove: tell,
        child: child,
      ),
    );
  }
}

/// Where the finger is: a white ring that shows on every colour.
void _paintThumb(Canvas canvas, Offset center, Color color) {
  canvas
    ..drawCircle(
      center,
      14,
      Paint()..color = OnImage.shadow.withValues(alpha: .45),
    )
    ..drawCircle(center, 13, Paint()..color = OnImage.text)
    ..drawCircle(center, 10, Paint()..color = color);
}

/// Every shade of a hue: whiter to the left, darker to the bottom.
class _ShadesPainter extends CustomPainter {
  _ShadesPainter(this.hsv, this.color);

  final HSVColor hsv;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    final shape = RRect.fromRectAndRadius(box, const Radius.circular(14));
    final hue = HSVColor.fromAHSV(1, hsv.hue, 1, 1).toColor();
    canvas
      ..drawRRect(
        shape,
        Paint()
          ..shader = LinearGradient(
            colors: [OnImage.text, hue],
          ).createShader(box),
      )
      ..drawRRect(
        shape,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [OnImage.shadow.withValues(alpha: 0), OnImage.shadow],
          ).createShader(box),
      );
    _paintThumb(
      canvas,
      Offset(
        (hsv.saturation * size.width).clamp(13, size.width - 13),
        ((1 - hsv.value) * size.height).clamp(13, size.height - 13),
      ),
      color,
    );
  }

  @override
  bool shouldRepaint(_ShadesPainter old) =>
      old.hsv != hsv || old.color != color;
}

class _HuePainter extends CustomPainter {
  _HuePainter(this.hue);

  final double hue;

  static final _rainbow = LinearGradient(
    colors: [
      for (var hue = 0.0; hue <= 360; hue += 60)
        HSVColor.fromAHSV(1, hue, 1, 1).toColor(),
    ],
  );

  @override
  void paint(Canvas canvas, Size size) {
    final track = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: size.width,
      height: 16,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(track, const Radius.circular(8)),
      Paint()..shader = _rainbow.createShader(track),
    );
    _paintThumb(
      canvas,
      Offset(
        (hue / 360 * size.width).clamp(13, size.width - 13),
        size.height / 2,
      ),
      HSVColor.fromAHSV(1, hue, 1, 1).toColor(),
    );
  }

  @override
  bool shouldRepaint(_HuePainter old) => old.hue != hue;
}

/// A colour with a hairline, so white shows on white.
class _Disc extends StatelessWidget {
  const _Disc(this.color, {required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: context.theme.colorScheme.outline),
      ),
    ),
  );
}

class _ReadyColor extends StatelessWidget {
  const _ReadyColor(this.color, {required this.selected, required this.onTap});

  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: '#${hexOf(color)}',
    child: InkResponse(
      radius: 22,
      onTap: onTap,
      child: SizedBox(
        width: 36,
        height: 44,
        child: Stack(
          alignment: Alignment.center,
          children: [
            _Disc(color, size: 30),
            if (selected)
              Icon(
                Icons.check_rounded,
                size: 18,
                color: BrandColors(
                  success: color,
                  accent: color,
                ).onAccentOn(context.theme.colorScheme),
              ),
          ],
        ),
      ),
    ),
  );
}

/// A corner of Kuchie in the picked colour: a cover with its badge, texts, a
/// marked bookmark and a button.
class _Preview extends StatelessWidget {
  const _Preview(this.color, this.brightness);

  final Color color;
  final Brightness brightness;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = schemeFor(AppTheme.custom, brightness, color);
    final brand = BrandColors(success: color, accent: color);
    final accent = brand.accentOn(colors);
    final onAccent = brand.onAccentOn(colors);
    Widget line(double width, Color color) => FractionallySizedBox(
      widthFactor: width,
      child: Container(
        height: 7,
        decoration: BoxDecoration(
          color: color,
          borderRadius: const BorderRadius.all(Radius.circular(4)),
        ),
      ),
    );
    return MediaQuery.withNoTextScaling(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: const BorderRadius.all(Radius.circular(16)),
          border: Border.all(color: context.theme.colorScheme.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    brightness == Brightness.light
                        ? l10n.themeModeLight
                        : l10n.themeModeDark,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurface,
                    ),
                  ),
                ),
                Icon(Icons.bookmark_rounded, size: 18, color: colors.primary),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Container(
                  width: 34,
                  height: 46,
                  alignment: Alignment.topLeft,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHighest,
                    borderRadius: const BorderRadius.all(Radius.circular(7)),
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: const BorderRadius.all(Radius.circular(4)),
                    ),
                    child: Text(
                      '3',
                      style: TextStyle(
                        fontSize: 10,
                        height: 1.4,
                        fontWeight: FontWeight.w700,
                        color: onAccent,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      line(.9, colors.onSurface),
                      const SizedBox(height: 6),
                      line(.6, colors.onSurfaceVariant),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              height: 28,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: ShapeDecoration(
                color: accent,
                shape: StadiumBorder(side: brand.accentEdgeOn(colors)),
              ),
              child: Text(
                l10n.resume,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: onAccent,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
