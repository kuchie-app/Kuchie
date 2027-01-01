import 'package:material_ui/material_ui.dart';

import '../../../utils/motion/reduce_motion.dart';
import '../../../widgets/newest_switcher_layout.dart';

/// Where one step of connecting is.
enum SyncStepState { waiting, running, done, failed, skipped }

/// One step: what it is, how it goes, and how far when it can tell.
class SyncStepView {
  const SyncStepView({
    required this.state,
    required this.title,
    this.detail,
    this.progress,
  });

  final SyncStepState state;
  final String title;
  final String? detail;

  /// 0–1 while running, when the step knows its size.
  final double? progress;
}

/// Connecting a server, step by step (Kuchie 2.1): a rail of marks in the
/// app's colors, each turning from a pulse to a check as its step ends.
class SyncStepList extends StatelessWidget {
  const SyncStepList({super.key, required this.steps});

  final List<SyncStepView> steps;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (index, step) in steps.indexed)
        _StepRow(step: step, last: index == steps.length - 1),
    ],
  );
}

class _StepRow extends StatelessWidget {
  const _StepRow({required this.step, required this.last});

  final SyncStepView step;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final active = step.state == SyncStepState.running;
    final muted =
        step.state == SyncStepState.waiting ||
        step.state == SyncStepState.skipped;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 32,
            child: Column(
              children: [
                _Mark(state: step.state),
                if (!last)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      decoration: BoxDecoration(
                        color: step.state == SyncStepState.done
                            ? scheme.primary
                            : scheme.outlineVariant,
                        borderRadius: BorderRadius.circular(1),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(top: 3, bottom: last ? 0 : 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    step.title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: muted ? scheme.onSurfaceVariant : null,
                      fontWeight: active ? FontWeight.w600 : null,
                    ),
                  ),
                  if (step.detail case final detail?) ...[
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: step.state == SyncStepState.failed
                            ? scheme.error
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (active && step.progress != null) ...[
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(end: step.progress!.clamp(0, 1)),
                        duration: const Duration(milliseconds: 300),
                        builder: (context, value, _) => LinearProgressIndicator(
                          value: value,
                          minHeight: 6,
                          backgroundColor: scheme.surfaceContainerHighest,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The step's mark: a ring while waiting, a pulse while running, a filled
/// check when done.
class _Mark extends StatefulWidget {
  const _Mark({required this.state});

  final SyncStepState state;

  @override
  State<_Mark> createState() => _MarkState();
}

class _MarkState extends State<_Mark> with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_Mark oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final animate =
        widget.state == SyncStepState.running && !context.reduceMotion;
    if (animate && !_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    } else if (!animate && _pulse.isAnimating) {
      _pulse.stop();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const size = 24.0;
    final child = switch (widget.state) {
      SyncStepState.done => Container(
        key: const ValueKey('done'),
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: scheme.primary,
          shape: BoxShape.circle,
        ),
        child: Icon(Icons.check_rounded, size: 16, color: scheme.onPrimary),
      ),
      SyncStepState.failed => Container(
        key: const ValueKey('failed'),
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          shape: BoxShape.circle,
        ),
        child: Icon(
          Icons.priority_high_rounded,
          size: 16,
          color: scheme.onErrorContainer,
        ),
      ),
      SyncStepState.running => AnimatedBuilder(
        key: const ValueKey('running'),
        animation: _pulse,
        builder: (context, _) => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: scheme.primary.withValues(alpha: 0.18 + 0.22 * _pulse.value),
            border: Border.all(color: scheme.primary, width: 2),
          ),
          child: Center(
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: scheme.primary,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
      ),
      SyncStepState.skipped => Container(
        key: const ValueKey('skipped'),
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: scheme.outlineVariant, width: 2),
        ),
        child: Icon(
          Icons.remove_rounded,
          size: 14,
          color: scheme.onSurfaceVariant,
        ),
      ),
      SyncStepState.waiting => Container(
        key: const ValueKey('waiting'),
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: scheme.outlineVariant, width: 2),
        ),
      ),
    };
    return AnimatedSwitcher(
      layoutBuilder: newestSwitcherLayout,
      duration: context.reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 250),
      transitionBuilder: (child, animation) =>
          ScaleTransition(scale: animation, child: child),
      child: child,
    );
  }
}
