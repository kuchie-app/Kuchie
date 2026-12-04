import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/db_keys.dart';
import '../../../../../../constants/enum.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../widgets/ios/apple_glass_capability.dart';
import '../../../../search/settings_highlight_target.dart';
import '../../../../widgets/settings_group_card/settings_group_card.dart';
import '../reader_setting_tiles.dart';
import 'reader_toolbar_prefs.dart';
import 'reader_toolbar_preview.dart';

/// Picks the reader's bottom toolbar and, for Custom, what is on it.
class ReaderToolbarPage extends ConsumerWidget {
  const ReaderToolbarPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style =
        ref.watch(readerToolbarStyleKeyProvider) ??
        DBKeys.readerToolbarStyle.initial;
    final custom = ref.watch(customReaderToolbarProvider);
    final save = ref.read(readerToolbarButtonNamesProvider.notifier).save;
    final editing = style == ReaderToolbarStyle.custom;

    Widget caption(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(28, 8, 28, 8),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: context.textTheme.bodySmall,
      ),
    );

    Widget change(ReaderToolbarButton button) {
      final used = custom.contains(button);
      final label = used ? context.l10n.remove : context.l10n.add;
      return TextButton(
        onPressed: used
            ? button == ReaderToolbarButton.settings
                  ? null
                  : () => save(custom.remove(button))
            : custom.full
            ? null
            : () => save(custom.add(button)),
        child: Text(
          label,
          semanticsLabel: '$label ${button.toLocale(context)}',
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsHighlightTarget(
          id: 'readerToolbar',
          child: ReaderSettingSegments<ReaderToolbarStyle>(
            values: ReaderToolbarStyle.values,
            selected: style,
            labelOf: (value) => value.toLocale(context),
            onSelected: ref.read(readerToolbarStyleKeyProvider.notifier).update,
          ),
        ),
        ReaderToolbarPreview(
          onChanged: editing ? save : null,
          layout: switch (style) {
            ReaderToolbarStyle.custom => custom,
            ReaderToolbarStyle.classic => classicReaderToolbar(
              floating: supportsAppleGlass(context),
              paged: false,
              doublePages: false,
            ),
            ReaderToolbarStyle.compact => ReaderToolbarLayout.compact,
          },
        ),
        if (editing) ...[
          caption(context.l10n.readerToolbarReorder),
          SettingsGroupHeading(label: context.l10n.readerToolbarButtons),
          if (custom.full) caption(context.l10n.readerToolbarFull),
          SettingsGroupCard(
            children: [
              for (final button in ReaderToolbarButton.values)
                ListTile(
                  leading: Icon(button.icon),
                  title: Text(button.toLocale(context)),
                  trailing: change(button),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Center(
            child: TextButton(
              onPressed: () => save(ReaderToolbarLayout.standard),
              child: Text(context.l10n.resetToDefault),
            ),
          ),
        ],
      ],
    );
  }
}
