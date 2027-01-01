import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'motion_tier.dart';

/// An icon that springs up once when what it stands for changes, as a heart
/// does when it fills. At rest it costs nothing.
class PopOnChange extends StatefulWidget {
  const PopOnChange({super.key, required this.value, required this.child});

  /// Null while a change the reader asked for is on its way; the change that
  /// follows is felt as well as seen.
  final Object? value;
  final Widget child;

  @override
  State<PopOnChange> createState() => _PopOnChangeState();
}

class _PopOnChangeState extends State<PopOnChange>
    with SingleTickerProviderStateMixin {
  late final _pop = AnimationController(vsync: this, value: 1);
  Object? _shown;
  bool _asked = false;

  @override
  void initState() {
    super.initState();
    _shown = widget.value;
  }

  @override
  void didUpdateWidget(PopOnChange old) {
    super.didUpdateWidget(old);
    final value = widget.value;
    if (value == null) {
      _asked = true;
      return;
    }
    final changed = _shown != null && _shown != value;
    final asked = _asked;
    _shown = value;
    _asked = false;
    if (!changed) return;
    if (asked) HapticFeedback.lightImpact().ignore();
    if (context.motionTier == MotionTier.off) return;
    _pop
      ..duration = context.motionDuration(const Duration(milliseconds: 360))
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaleTransition(
    scale: _pop
        .drive(CurveTween(curve: context.motionCurve(Curves.easeOutBack)))
        .drive(Tween(begin: .6, end: 1)),
    child: widget.child,
  );
}
