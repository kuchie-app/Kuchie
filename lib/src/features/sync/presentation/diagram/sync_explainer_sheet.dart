import 'package:material_ui/material_ui.dart';

import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/motion/reduce_motion.dart';
import '../../../../widgets/app_bottom_sheet.dart';
import '../../../local_collection/presentation/local_ui.dart';
import '../../domain/diagram/sync_scene.dart';
import '../sync_hero_card.dart';
import 'sync_diagram.dart';
import 'sync_explainer.dart';

/// How sync works in three steps, over the page it is opened from.
Future<void> showSyncExplainer(BuildContext context) =>
    showAppBottomSheet<void>(
      context: context,
      builder: (_) => const _SyncExplainerSheet(),
    );

class _SyncExplainerSheet extends StatefulWidget {
  const _SyncExplainerSheet();

  @override
  State<_SyncExplainerSheet> createState() => _SyncExplainerSheetState();
}

class _SyncExplainerSheetState extends State<_SyncExplainerSheet> {
  final explainer = SyncExplainer();
  var _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    explainer.start(manual: context.reduceMotion);
  }

  @override
  void dispose() {
    explainer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AppSheetHeader(title: localText(context, 'How it works', 'Cara kerja')),
      Flexible(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: ListenableBuilder(
            listenable: explainer,
            builder: (context, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: explainer.next,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ExcludeSemantics(
                        child: SyncDiagram(scene: explainer.scene),
                      ),
                      const SizedBox(height: 16),
                      // As tall as the longest step, so the sheet stays put.
                      IndexedStack(
                        alignment: Alignment.topCenter,
                        index: explainer.step,
                        children: [
                          for (final (_, _, caption) in explainerSteps)
                            Text(
                              syncCopy(context, caption),
                              textAlign: TextAlign.center,
                              style: context.theme.textTheme.titleMedium,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                _StepDots(step: explainer.step, onStep: explainer.goTo),
              ],
            ),
          ),
        ),
      ),
    ],
  );
}

class _StepDots extends StatelessWidget {
  const _StepDots({required this.step, required this.onStep});

  final int step;
  final ValueChanged<int> onStep;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < SyncExplainer.stepCount; i++)
            Semantics(
              button: true,
              selected: i == step,
              label: localText(context, 'Step ${i + 1}', 'Langkah ${i + 1}'),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onStep(i),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: AnimatedContainer(
                    duration: context.reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    width: i == step ? 20 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: i == step ? scheme.primary : scheme.outlineVariant,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
