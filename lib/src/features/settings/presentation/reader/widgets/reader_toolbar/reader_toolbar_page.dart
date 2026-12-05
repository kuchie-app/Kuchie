import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/db_keys.dart';
import '../../../../../../constants/enum.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../widgets/ios/apple_glass_capability.dart';
import '../../../../../manga_book/presentation/reader/translation/page_translation_service.dart';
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
    final saved = ref.watch(customReaderToolbarProvider);
    final custom = ref.watch(readerToolbarDraftProvider) ?? saved;
    final edit = ref.read(readerToolbarDraftProvider.notifier).edit;
    final free = custom.freeSlots;
    final editing = style == ReaderToolbarStyle.custom;
    final translation =
        ref.watch(pageTranslationCapabilitiesProvider).value?.available ??
        false;

    Widget caption(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(28, 8, 28, 8),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: context.textTheme.bodySmall,
      ),
    );

    Widget tile(
      IconData icon,
      String title, {
      required bool used,
      required ReaderToolbarLayout? next,
    }) {
      final label = used ? context.l10n.remove : context.l10n.add;
      return ListTile(
        leading: Icon(icon),
        title: Text(title),
        trailing: TextButton(
          onPressed: next == null ? null : () => edit(next),
          child: Text(label, semanticsLabel: '$label $title'),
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
          onChanged: editing ? edit : null,
          translation: translation,
          layout: switch (style) {
            ReaderToolbarStyle.custom => custom,
            ReaderToolbarStyle.classic => classicReaderToolbar(
              floating: appleGlassEnabled(context),
              paged: false,
              doublePages: false,
              translation: translation,
            ),
            ReaderToolbarStyle.compact => ReaderToolbarLayout.compact,
          },
        ),
        if (editing) ...[
          caption(context.l10n.readerToolbarReorder),
          SettingsGroupHeading(label: context.l10n.readerToolbarButtons),
          if (free.isEmpty) caption(context.l10n.readerToolbarFull),
          SettingsGroupCard(
            children: [
              tile(
                kReaderToolbarSeekBarIcon,
                context.l10n.readerToolbarSeekBar,
                used: custom.seekBar != null,
                next: custom.seekBar != null
                    ? custom.removeSeekBar()
                    : custom.addSeekBar(),
              ),
              for (final button in ReaderToolbarButton.values)
                if (button.availableWith(translation: translation))
                  tile(
                    button.icon,
                    button.toLocale(context),
                    used: custom.contains(button),
                    next: custom.contains(button)
                        ? custom.remove(button)
                        : free.isEmpty
                        ? null
                        : custom.place(button, free.first),
                  ),
            ],
          ),
          const SizedBox(height: 16),
          Center(
            child: TextButton(
              onPressed: () => edit(ReaderToolbarLayout.standard),
              child: Text(context.l10n.resetToDefault),
            ),
          ),
        ],
      ],
    );
  }
}

/// Keeps the changes made to the Custom toolbar.
class ReaderToolbarSaveButton extends ConsumerWidget {
  const ReaderToolbarSaveButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style =
        ref.watch(readerToolbarStyleKeyProvider) ??
        DBKeys.readerToolbarStyle.initial;
    if (style != ReaderToolbarStyle.custom) return const SizedBox.shrink();
    return TextButton(
      onPressed: ref.watch(readerToolbarDraftProvider) == null
          ? null
          : ref.read(readerToolbarDraftProvider.notifier).save,
      child: Text(context.l10n.save),
    );
  }
}
