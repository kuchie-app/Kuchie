import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/db_keys.dart';
import '../../../../../../constants/enum.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../../../../widgets/ios/apple_glass_capability.dart';
import '../../../../../../widgets/ios/side_bar.dart';
import '../../../../../local_collection/presentation/local_ui.dart';
import '../../../../../manga_book/presentation/reader/translation/page_translation_settings.dart';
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
    final translation = ref.watch(pageTranslationPossibleProvider) ?? false;

    Widget caption(String text) => Padding(
      padding: EdgeInsets.fromLTRB(28, 8, 28, 8).onDesktopPageLine(context),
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

    final pick = ref.read(readerToolbarStyleKeyProvider.notifier).update;
    final beside = ReaderToolbarPreview.sideBarOf(context) != null;
    // iOS: the toolbar first, then the styles as a check list.
    final ios = settingsUseIOSGroups(context);
    final styles = SettingsHighlightTarget(
      id: 'readerToolbar',
      child: ios
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SettingsGroupHeading(
                  label: localText(context, 'Style', 'Gaya'),
                ),
                SettingsGroupCard(
                  children: [
                    for (final value in ReaderToolbarStyle.values)
                      SettingsCheckRow(
                        title: value.toLocale(context),
                        subtitle: _styleNote(context, value, beside: beside),
                        selected: value == style,
                        onTap: () => pick(value),
                      ),
                  ],
                ),
              ],
            )
          : ReaderSettingSegments<ReaderToolbarStyle>(
              values: ReaderToolbarStyle.values,
              selected: style,
              labelOf: (value) => value.toLocale(context),
              onSelected: pick,
            ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!ios) styles,
        if (ios) const SizedBox(height: 8),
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
        if (ios) ...[const SizedBox(height: 8), styles],
        if (editing) ...[
          caption(
            beside
                ? localText(
                    context,
                    'Hold a button to drag it up or down, and tap + to add '
                        'something.',
                    'Tahan tombol untuk menggesernya naik atau turun, dan '
                        'ketuk + untuk menambah.',
                  )
                : context.l10n.readerToolbarReorder,
          ),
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

/// [beside]: the reader has its buttons beside the page, on an iPhone Duo.
String _styleNote(
  BuildContext context,
  ReaderToolbarStyle style, {
  required bool beside,
}) => switch (style) {
  ReaderToolbarStyle.classic when beside => localText(
    context,
    'Buttons beside the page, the page slider below.',
    'Tombol di samping halaman, slider halaman di bawah.',
  ),
  ReaderToolbarStyle.compact when beside => localText(
    context,
    'Only the slider and the main buttons.',
    'Hanya slider dan tombol utama.',
  ),
  ReaderToolbarStyle.classic => localText(
    context,
    'Buttons on top, the page slider below.',
    'Tombol di atas, slider halaman di bawah.',
  ),
  ReaderToolbarStyle.compact => localText(
    context,
    'One row: the slider and the main buttons.',
    'Satu baris: slider dan tombol utama.',
  ),
  ReaderToolbarStyle.custom => localText(
    context,
    'Pick and arrange the buttons yourself.',
    'Pilih dan atur tombolnya sendiri.',
  ),
};

/// Keeps the changes made to the Custom toolbar.
class ReaderToolbarSaveButton extends ConsumerWidget implements WordedAction {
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
