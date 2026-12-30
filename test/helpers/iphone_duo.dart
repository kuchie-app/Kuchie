import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// The screens of an iPhone Duo in points, with the room it keeps for its
/// camera and status bar, as its simulator reports them.
enum DuoPose {
  closed(Size(466, 678), FakeViewPadding(right: 84, bottom: 34)),
  closedTurned(Size(678, 466), FakeViewPadding(left: 84, bottom: 34)),
  open(Size(951, 669), FakeViewPadding(right: 84, bottom: 34)),
  openTurned(Size(669, 951), FakeViewPadding(top: 82, bottom: 34));

  const DuoPose(this.size, this.safe);

  final Size size;
  final FakeViewPadding safe;

  /// Folded, unfolded and turned, back and forth, from [closed].
  static const trip = [open, closed, openTurned, open, closedTurned, closed];

  /// What is left of the screen beside the camera and above the home bar.
  Rect get free => Rect.fromLTRB(
    safe.left,
    safe.top,
    size.width - safe.right,
    size.height - safe.bottom,
  );

  /// The next frame is laid out in this pose.
  void apply(WidgetTester tester) => tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size
    ..padding = safe
    ..viewPadding = safe;
}
