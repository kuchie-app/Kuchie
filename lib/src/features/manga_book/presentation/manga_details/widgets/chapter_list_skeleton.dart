import 'package:material_ui/material_ui.dart';

import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/motion/reduce_motion.dart';

/// A gentle pulse for placeholder shapes; reduced motion keeps them still.
class SkeletonPulse extends StatefulWidget {
  const SkeletonPulse({super.key, required this.child});

  final Widget child;

  @override
  State<SkeletonPulse> createState() => _SkeletonPulseState();
}

class _SkeletonPulseState extends State<SkeletonPulse>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
    lowerBound: .45,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.reduceMotion) {
      _pulse
        ..stop()
        ..value = .7;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: _pulse, child: widget.child);
}

/// One rounded placeholder shape, in the faint text colour.
class SkeletonBar extends StatelessWidget {
  const SkeletonBar({
    super.key,
    this.width = double.infinity,
    required this.height,
    this.circle = false,
    this.radius = 6,
  });

  final double width;
  final double height;
  final bool circle;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .1),
      shape: circle ? BoxShape.circle : BoxShape.rectangle,
      borderRadius: circle ? null : BorderRadius.circular(radius),
    ),
  );
}

/// Placeholder chapter rows shown while the source lists the chapters, so
/// the page shows where they will land instead of an empty space.
class ChapterListSkeleton extends StatelessWidget {
  const ChapterListSkeleton({super.key, this.rows = 8});

  final int rows;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: context.l10n.loadingChapters,
      child: ExcludeSemantics(
        child: SkeletonPulse(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var row = 0; row < rows; row++)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Varied widths read as titles, not a grid.
                            FractionallySizedBox(
                              widthFactor: const [.62, .48, .7, .55][row % 4],
                              child: const SkeletonBar(height: 16),
                            ),
                            const SizedBox(height: 8),
                            const SkeletonBar(width: 84, height: 12),
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      const SkeletonBar(width: 24, height: 24, circle: true),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
