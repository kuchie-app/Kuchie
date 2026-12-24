import 'package:material_ui/material_ui.dart';

import '../../../widgets/desktop/desktop_page_frame.dart';
import '../../settings/widgets/settings_group_card/settings_group_card.dart';
import 'connect_stage.dart';
import 'sync_step_list.dart';

/// iOS connect flow (design: SyncFlow): the card at the top of each step,
/// with its stage, what the step is, and a line under it.
class ConnectHeroCard extends StatelessWidget {
  const ConnectHeroCard({
    super.key,
    required this.stage,
    required this.title,
    this.body,
  });

  final Widget stage;
  final String title;
  final String? body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 14, 16, 0).onDesktopPageLine(context),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.cardTheme.color ?? scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(26),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              stage,
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 14, 4, 2),
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              if (body case final body?)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                  child: Text(
                    body,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.4,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Room between two groups that have no heading.
class ConnectGroupGap extends StatelessWidget {
  const ConnectGroupGap({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox(height: 24);
}

/// The steps of connecting as rows of a group: a mark, the step, what it is
/// doing, and a bar when it knows how far it is. With [pop], checks pop in
/// one after another.
class ConnectStepRows extends StatelessWidget {
  const ConnectStepRows({super.key, required this.steps, this.pop = false});

  final List<SyncStepView> steps;
  final bool pop;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SettingsGroupCard(
      children: [
        for (final (i, step) in steps.indexed)
          MergeSemantics(
            child: ListTile(
              leading: ConnectStepMark(
                state: step.state,
                popDelay: pop ? Duration(milliseconds: 200 * (i + 1)) : null,
              ),
              minLeadingWidth: 0,
              horizontalTitleGap: 12,
              title: Text(step.title),
              subtitle: step.detail == null && step.progress == null
                  ? null
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (step.detail case final detail?)
                          Text(
                            detail,
                            style: TextStyle(
                              color: step.state == SyncStepState.failed
                                  ? scheme.error
                                  : scheme.onSurfaceVariant,
                            ),
                          ),
                        if (step.progress case final progress?) ...[
                          const SizedBox(height: 6),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: TweenAnimationBuilder<double>(
                              tween: Tween(end: progress.clamp(0, 1)),
                              duration: const Duration(milliseconds: 250),
                              builder: (context, value, _) =>
                                  LinearProgressIndicator(
                                    value: value,
                                    minHeight: 4,
                                    color: scheme.primary,
                                    backgroundColor:
                                        scheme.surfaceContainerHighest,
                                  ),
                            ),
                          ),
                        ],
                      ],
                    ),
            ),
          ),
      ],
    );
  }
}

/// The step's way on: a round, full-width button, under what is on the page.
class ConnectPillButton extends StatelessWidget {
  const ConnectPillButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(16, 16, 16, 0).onDesktopPageLine(context),
    child: FilledButton(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(50),
        shape: const StadiumBorder(),
        // Flat, as designed: no glow under it.
        elevation: 0,
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
      ),
      onPressed: onPressed,
      child: Text(label),
    ),
  );
}

/// One iOS step: the groups scroll edge to edge, the button comes last.
class ConnectIOSPage extends StatelessWidget {
  const ConnectIOSPage({super.key, required this.children, this.action});

  final List<Widget> children;
  final ({String label, VoidCallback? onPressed})? action;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    // The page goes on under the home indicator, its end stops above it.
    bottom: false,
    child: SingleChildScrollView(
      padding: EdgeInsets.only(
        bottom: 24 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...children,
          if (action case (:final label, :final onPressed))
            ConnectPillButton(label: label, onPressed: onPressed),
        ],
      ),
    ),
  );
}
