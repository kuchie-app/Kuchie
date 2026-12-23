import 'package:material_ui/material_ui.dart';

import '../../../utils/platform/platform_runtime.dart';
import '../../../widgets/coming_soon_badge.dart';
import '../../local_collection/presentation/local_ui.dart';
import '../../settings/widgets/settings_group_card/settings_group_card.dart';
import '../domain/diagram/sync_methods.dart';
import 'sync_hero_card.dart';

/// Every method; "Coming soon" ones are shown disabled, like the mockup.
class SyncMethodList extends StatelessWidget {
  const SyncMethodList({
    super.key,
    required this.selected,
    this.serverAddress,
    this.paused = false,
    this.onSelect,
  });

  final SyncMethodKind selected;
  final String? serverAddress;

  /// The Suwayomi server is kept while sync is off.
  final bool paused;

  /// Called for methods this version supports; null makes them read-only.
  final ValueChanged<SyncMethodKind>? onSelect;

  @override
  Widget build(BuildContext context) => SettingsGroupCard(
    children: [
      for (final method in syncMethods.values)
        // iCloud has no way in for Android apps.
        if (method.kind != SyncMethodKind.icloud || !isAndroidRuntime)
          _MethodRow(
            method: method,
            selected: method.kind == selected,
            subtitle:
                method.kind == SyncMethodKind.suwayomi && serverAddress != null
                ? paused
                      ? localText(
                          context,
                          'Paused · $serverAddress',
                          'Dijeda · $serverAddress',
                        )
                      : serverAddress!
                : syncCopy(context, method.description),
            onTap: method.available && onSelect != null
                ? () => onSelect!(method.kind)
                : null,
          ),
    ],
  );
}

class _MethodRow extends StatelessWidget {
  const _MethodRow({
    required this.method,
    required this.selected,
    required this.subtitle,
    required this.onTap,
  });

  final SyncMethodSpec method;
  final bool selected;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final name = method.kind == SyncMethodKind.local
        ? localText(context, 'Off', 'Mati')
        : syncCopy(context, method.name);
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      child: ListTile(
        leading: Icon(
          selected
              ? Icons.radio_button_checked_rounded
              : Icons.radio_button_unchecked_rounded,
          color: selected ? scheme.primary : scheme.onSurfaceVariant,
        ),
        title: Text(name),
        subtitle: Text(subtitle),
        trailing: method.available
            ? method.kind == SyncMethodKind.suwayomi
                  ? const RowChevron()
                  : null
            : const ComingSoonBadge(),
        onTap: onTap,
        enabled: onTap != null || selected,
      ),
    );
  }
}
