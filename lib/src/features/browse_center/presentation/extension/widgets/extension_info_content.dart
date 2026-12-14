import 'package:material_ui/material_ui.dart';

import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../widgets/desktop/desktop_top_bar.dart';
import '../../../../settings/widgets/settings_group_card/settings_group_card.dart';

/// An extension's page: a header with its icon, name and actions, then its
/// details and its sources in rounded groups like a settings page.
class ExtensionInfoContent extends StatelessWidget {
  const ExtensionInfoContent({
    super.key,
    required this.name,
    required this.language,
    required this.version,
    required this.icon,
    required this.actions,
    required this.sources,
    this.restricted = false,
    this.store,
    this.library,
  });

  final String name;
  final String language;
  final String version;
  final Widget icon;

  /// Install, update, reinstall and uninstall, as icons beside the name.
  final Widget actions;

  /// The sources group, or a loading or error state in its place.
  final Widget sources;
  final bool restricted;
  final String? store;
  final String? library;

  static const iconSize = 64.0;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final grey = context.theme.colorScheme.onSurfaceVariant;
    Widget detail(String title, String value) => ListTile(
      title: Text(title),
      trailing: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 200),
        child: Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.end,
          style: TextStyle(color: grey, fontSize: 16),
        ),
      ),
    );
    return Center(
      child: ConstrainedBox(
        constraints: settingsPageConstraints(context),
        child: ListView(
          // From under the bar, which the page scrolls on behind.
          padding: EdgeInsets.fromLTRB(
            0,
            MediaQuery.paddingOf(context).top + 8,
            0,
            MediaQuery.paddingOf(context).bottom + 24,
          ),
          children: [
            Padding(
              // The icons' right edge lines up with the values in the group below.
              padding: const EdgeInsets.fromLTRB(20, 0, 24, 0),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: SizedBox.square(dimension: iconSize, child: icon),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: context.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            language,
                            'v$version',
                            if (restricted) l10n.nsfw18,
                          ].join(' · '),
                          style: TextStyle(color: grey),
                        ),
                      ],
                    ),
                  ),
                  actions,
                ],
              ),
            ),
            const SizedBox(height: 20),
            SettingsGroupCard(
              children: [
                detail(l10n.extensionVersion, version),
                detail(l10n.extensionLanguage, language),
                if (store case final value?) detail(l10n.extensionStore, value),
                if (library case final value?)
                  detail(l10n.extensionLibrary, value),
              ],
            ),
            sources,
          ],
        ),
      ),
    );
  }
}
