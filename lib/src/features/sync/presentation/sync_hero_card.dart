import 'package:material_ui/material_ui.dart';

import '../../../utils/device_name.dart';
import '../../../utils/extensions/custom_extensions.dart';
import '../../../utils/motion/motion_tier.dart';
import '../../../widgets/desktop/desktop_page_frame.dart';
import '../../local_collection/presentation/local_ui.dart';
import '../../settings/widgets/settings_group_card/settings_group_card.dart';
import '../domain/diagram/sync_methods.dart';
import '../domain/diagram/sync_scene.dart';
import 'diagram/sync_diagram.dart';

String syncCopy(BuildContext context, SyncCopy copy) =>
    localText(context, copy.en, copy.id);

/// "2 minutes ago", in the app's language.
String syncAgo(BuildContext context, DateTime at, {DateTime? now}) {
  final l10n = context.l10n;
  final elapsed = (now ?? DateTime.now()).difference(at);
  if (elapsed.inMinutes < 1) return l10n.justNow;
  if (elapsed.inHours < 1) return l10n.minutesAgo(elapsed.inMinutes);
  if (elapsed.inDays < 1) return l10n.hoursAgo(elapsed.inHours);
  return l10n.daysAgo(elapsed.inDays);
}

/// The status line: the status, then its detail, such as how long ago.
String syncStatusLine(BuildContext context, SyncScene scene, {DateTime? now}) {
  final status = syncCopy(context, scene.copy.status);
  final detail = switch (scene.detail) {
    AgoDetail(:final at) => syncAgo(context, at, now: now),
    PendingDetail(:final count) => context.l10n.localChangeCount(count),
    ProgressDetail(:final progress) => localText(
      context,
      '${progress.done} of ${progress.total}',
      '${progress.done} dari ${progress.total}',
    ),
    null => null,
  };
  return detail == null ? status : '$status · $detail';
}

/// The top of the Sync page (design 3.2): method and status pills, the live
/// diagram, what syncs, one status line, one explanation and one action.
class SyncHeroCard extends StatelessWidget {
  const SyncHeroCard({
    super.key,
    required this.scene,
    this.onPrimary,
    this.lowPower = false,
    this.stale = false,
    this.lastSuccessAt,
    this.celebrate = false,
    this.now,
    this.cta,
    this.downloadsAt,
  });

  final SyncScene scene;

  /// Where downloads are kept, replacing the method's own note.
  final SyncCopy? downloadsAt;

  /// Replaces the scene's own action, such as Turn sync on while paused.
  final SyncCta? cta;

  /// The main action; null leaves the button disabled.
  final VoidCallback? onPrimary;
  final bool lowPower;

  /// Waiting for the server for over a week: banner and Kiri offline.
  final bool stale;
  final DateTime? lastSuccessAt;

  /// The first sync just finished: Kiri complete.
  final bool celebrate;

  /// For tests.
  final DateTime? now;

  @override
  Widget build(BuildContext context) =>
      settingsUseIOSGroups(context) ? _buildIOS(context) : _buildCard(context);

  /// iOS, like the other special pages: a quiet stage without labels, the
  /// status and one line under it, the action, then the explanation and
  /// what syncs below the card.
  Widget _buildIOS(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final detail = syncStatusLine(context, scene, now: now);
    final status = syncCopy(context, scene.copy.status);
    final pill = syncCopy(context, scene.spec.pill);
    final line = detail == status
        ? pill
        : '$pill · ${detail.substring(status.length + 3)}';
    final explain = syncCopy(context, scene.copy.explain);
    final kiri = celebrate
        ? 'complete'
        : stale && scene.status == SyncStatusKind.waiting
        ? 'offline'
        : null;
    final progress = switch (scene.detail) {
      ProgressDetail(:final progress) when progress.total > 0 =>
        progress.done / progress.total,
      _ => null,
    };
    final legend = switch (downloadsAt) {
      final where? => legendWithDownloadsAt(scene.method.legend, where),
      null => scene.method.legend,
    };
    final card = DecoratedBox(
      decoration: BoxDecoration(
        color: theme.cardTheme.color ?? scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(26),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  container: true,
                  label: '$detail. $explain',
                  child: ExcludeSemantics(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: ColoredBox(
                        color: scheme.surfaceContainerLowest,
                        child: _Trim(
                          // Without labels the drawing fills less of its
                          // height: leave out the empty bands.
                          child: SyncDiagram(
                            scene: scene,
                            showLabels: false,
                            lowPower: lowPower,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(4, 14, kiri == null ? 4 : 84, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        status,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      _StatusPill(
                        label: line,
                        tone: scene.spec.tone,
                        still: scene.spec.still,
                        bare: true,
                      ),
                      if (progress != null) ...[
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 5,
                            backgroundColor: scheme.surfaceContainerHighest,
                          ),
                        ),
                      ],
                      if (stale &&
                          scene.status == SyncStatusKind.waiting &&
                          lastSuccessAt != null) ...[
                        const SizedBox(height: 10),
                        _StaleBanner(since: lastSuccessAt!),
                      ],
                    ],
                  ),
                ),
                if (!scene.figures.apart) ...[
                  const SizedBox(height: 14),
                  _PrimaryButton(cta: cta ?? scene.cta, onPressed: onPrimary),
                ],
              ],
            ),
            if (kiri != null)
              Positioned(
                right: -4,
                bottom: 52,
                child: ExcludeSemantics(
                  child: Image.asset(
                    'assets/kuchie/character/$kiri.webp',
                    width: 84,
                    height: 84,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 16,
          ).onDesktopPageLine(context),
          child: card,
        ),
        SettingsGroupFooter(explain),
        // Apart, nothing syncs: no list of it.
        if (!scene.figures.apart) ...[
          SettingsGroupHeading(
            label: localText(context, 'What syncs', 'Yang disinkronkan'),
          ),
          SettingsGroupCard(
            children: [
              for (final item in legend)
                ListTile(
                  title: Text(syncCopy(context, item.label)),
                  subtitle: item.note == null
                      ? null
                      : Text(syncCopy(context, item.note!)),
                  trailing: Icon(
                    item.synced ? Icons.check_rounded : Icons.remove_rounded,
                    color: item.synced
                        ? scheme.primary
                        : scheme.onSurfaceVariant,
                    semanticLabel: item.synced
                        ? localText(context, 'synced', 'disinkronkan')
                        : localText(
                            context,
                            'not synced',
                            'tidak disinkronkan',
                          ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildCard(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final status = syncStatusLine(context, scene, now: now);
    final explain = syncCopy(context, scene.copy.explain);
    final kiri = celebrate
        ? 'complete'
        : stale && scene.status == SyncStatusKind.waiting
        ? 'offline'
        : null;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: scheme.outlineVariant),
      ),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: _MethodPill(
                      icon: scene.method.pill,
                      label: syncCopy(context, scene.method.name),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _StatusPill(
                    label: syncCopy(context, scene.spec.pill),
                    tone: scene.spec.tone,
                    still: scene.spec.still,
                  ),
                ],
              ),
              Semantics(
                container: true,
                label: '$status. $explain',
                child: ExcludeSemantics(
                  child: SyncDiagram(scene: scene, lowPower: lowPower),
                ),
              ),
              // Apart, nothing syncs: no list of it and no Sync now.
              if (!scene.figures.apart)
                _Legend(
                  items: switch (downloadsAt) {
                    final where? => legendWithDownloadsAt(
                      scene.method.legend,
                      where,
                    ),
                    null => scene.method.legend,
                  },
                ),
              const SizedBox(height: 12),
              Padding(
                padding: EdgeInsets.only(right: kiri == null ? 0 : 84),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      status,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      explain,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    if (stale &&
                        scene.status == SyncStatusKind.waiting &&
                        lastSuccessAt != null) ...[
                      const SizedBox(height: 10),
                      _StaleBanner(since: lastSuccessAt!),
                    ],
                  ],
                ),
              ),
              if (!scene.figures.apart) ...[
                const SizedBox(height: 14),
                _PrimaryButton(cta: cta ?? scene.cta, onPressed: onPrimary),
              ],
            ],
          ),
          if (kiri != null)
            Positioned(
              right: -4,
              bottom: 52,
              child: ExcludeSemantics(
                child: Image.asset(
                  'assets/kuchie/character/$kiri.webp',
                  width: 84,
                  height: 84,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MethodPill extends StatelessWidget {
  const _MethodPill({required this.icon, required this.label});

  final MethodPillIcon? icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _Pill(
      children: [
        if (icon != null) ...[
          Icon(
            switch (icon!) {
              MethodPillIcon.phone =>
                kuchieOnTablet
                    ? Icons.tablet_mac_rounded
                    : Icons.smartphone_rounded,
              MethodPillIcon.server => Icons.dns_outlined,
              MethodPillIcon.cloud => Icons.cloud_outlined,
            },
            size: 15,
            color: scheme.primary,
          ),
          const SizedBox(width: 6),
        ],
        Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
      ],
    );
  }
}

/// Shows the diagram's middle 214 points, where its figures are.
class _Trim extends StatelessWidget {
  const _Trim({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: SizedBox(
      height: diagramHeight - 48,
      child: OverflowBox(
        minHeight: diagramHeight,
        maxHeight: diagramHeight,
        alignment: const Alignment(0, -.42),
        child: child,
      ),
    ),
  );
}

class _Pill extends StatelessWidget {
  const _Pill({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: DefaultTextStyle.merge(
        style: theme.textTheme.labelMedium?.copyWith(
          fontWeight: FontWeight.w600,
        ),
        maxLines: 1,
        child: Row(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
  }
}

class _StatusPill extends StatefulWidget {
  const _StatusPill({
    required this.label,
    required this.tone,
    required this.still,
    this.bare = false,
  });

  final String label;
  final PillTone tone;
  final bool still;

  /// Just the dot and the words, without the outline.
  final bool bare;

  @override
  State<_StatusPill> createState() => _StatusPillState();
}

class _StatusPillState extends State<_StatusPill>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  void _update() {
    if (widget.still || !context.motionLoops) {
      _pulse
        ..stop()
        ..value = 0;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update();
  }

  @override
  void didUpdateWidget(_StatusPill old) {
    super.didUpdateWidget(old);
    _update();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = switch (widget.tone) {
      PillTone.accent => scheme.primary,
      PillTone.muted => scheme.onSurfaceVariant,
      PillTone.danger => scheme.error,
    };
    final children = [
      SizedBox.square(
        dimension: 14,
        child: AnimatedBuilder(
          animation: _pulse,
          builder: (context, _) =>
              CustomPaint(painter: _DotPainter(color, _pulse.value)),
        ),
      ),
      const SizedBox(width: 4),
      if (widget.bare)
        Flexible(
          child: Text(
            widget.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
        )
      else
        Text(widget.label),
    ];
    return widget.bare ? Row(children: children) : _Pill(children: children);
  }
}

class _DotPainter extends CustomPainter {
  _DotPainter(this.color, this.phase);

  final Color color;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    canvas.drawCircle(center, 4, Paint()..color = color);
    if (phase > 0) {
      canvas.drawCircle(
        center,
        4 + phase * 3,
        Paint()
          ..color = color.withValues(alpha: (1 - phase) * .8)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_DotPainter old) =>
      old.color != color || old.phase != phase;
}

class _Legend extends StatelessWidget {
  const _Legend({required this.items});

  final List<LegendItem> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      label: localText(context, 'What syncs', 'Yang disinkronkan'),
      container: true,
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final item in items)
            Semantics(
              container: true,
              label: [
                syncCopy(context, item.label),
                if (item.note != null) syncCopy(context, item.note!),
                item.synced
                    ? localText(context, 'synced', 'disinkronkan')
                    : localText(context, 'not synced', 'tidak disinkronkan'),
              ].join(', '),
              child: ExcludeSemantics(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: item.synced ? '✓ ' : '– ',
                          style: TextStyle(
                            color: item.synced
                                ? scheme.primary
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                        TextSpan(text: syncCopy(context, item.label)),
                        if (item.note != null)
                          TextSpan(
                            text: ' ${syncCopy(context, item.note!)}',
                            style: TextStyle(
                              fontWeight: FontWeight.w500,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: item.synced
                          ? scheme.onSurface
                          : scheme.onSurfaceVariant,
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

class _StaleBanner extends StatelessWidget {
  const _StaleBanner({required this.since});

  final DateTime since;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final date = MaterialLocalizations.of(
      context,
    ).formatMediumDate(since.toLocal());
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        localText(
          context,
          'Not synced since $date. Your changes are safe on this iPhone.',
          'Belum tersinkron sejak $date. Perubahan aman di iPhone.',
        ),
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurface,
        ),
      ),
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({required this.cta, required this.onPressed});

  final SyncCta cta;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final label = Text(syncCopy(context, cta.label));
    final action = cta.enabled ? onPressed : null;
    const size = Size.fromHeight(48);
    return cta.secondary
        ? OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: size),
            onPressed: action,
            child: label,
          )
        : FilledButton(
            style: FilledButton.styleFrom(minimumSize: size),
            onPressed: action,
            child: label,
          );
  }
}
