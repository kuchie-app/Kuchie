import 'package:flutter/widgets.dart';

/// A line of text that gets up to a quarter smaller where it lacks room,
/// before its end is cut off.
class ShrinkToFit extends StatelessWidget {
  const ShrinkToFit({
    super.key,
    this.alignment = AlignmentDirectional.center,
    required this.child,
  });

  final AlignmentGeometry alignment;
  final Text child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: alignment,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: box.maxWidth / .75),
        child: child,
      ),
    ),
  );
}
