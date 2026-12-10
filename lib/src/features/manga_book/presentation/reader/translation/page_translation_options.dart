// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../global_providers/global_providers.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../widgets/app_bottom_sheet.dart';
import '../../../../../widgets/compact_switch.dart';
import '../../../../../widgets/popup_widgets/app_dialog.dart';
import '../../../../local_collection/presentation/local_ui.dart';
import 'ai_translate.dart';
import 'ai_translate_screen.dart';
import 'google_cloud_screen.dart';
import 'google_cloud_translate.dart';
import 'page_clean.dart';
import 'page_translation_service.dart';
import 'page_translation_settings.dart';
import 'page_translation_text.dart';

/// The options shared by Settings › Translation and the reader's
/// Translate button, so both always read the same.

/// Translate pages on or off. Off and greyed out where the device cannot
/// translate.
class PageTranslationSwitchTile extends ConsumerWidget {
  const PageTranslationSwitchTile({super.key, this.showSubtitle = true});

  final bool showSubtitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final available = ref.watch(pageTranslationPossibleProvider) ?? false;
    final enabled = ref.watch(pageTranslationEnabledProvider) ?? false;
    return CompactSwitchListTile(
      controlAffinity: ListTileControlAffinity.trailing,
      secondary: const Icon(FluentIcons.translate_24_regular),
      title: Text(localText(context, 'Translate pages', 'Terjemahkan halaman')),
      subtitle: showSubtitle
          ? Text(
              localText(
                context,
                'Written over the page in your language',
                'Ditulis di atas halaman dalam bahasamu',
              ),
            )
          : null,
      value: enabled && available,
      onChanged: available
          ? (value) {
              ref.read(pageTranslationEnabledProvider.notifier).update(value);
              ref.read(pageTranslationServiceProvider).resetFailures();
            }
          : null,
    );
  }
}

/// Clean translation on or off: the original text is erased and the
/// translation lettered in its place. Turning it on says what the drawing
/// model is for and lets the reader choose to download it or go without.
class PageCleanTile extends ConsumerWidget {
  const PageCleanTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final possible =
        (ref.watch(pageTranslationPossibleProvider) ?? false) &&
        ref.watch(pageCleanPossibleProvider);
    final enabled = ref.watch(pageCleanEnabledProvider) ?? false;
    final on = enabled && possible;
    return CompactSwitchListTile(
      key: const ValueKey('translation-clean'),
      controlAffinity: ListTileControlAffinity.trailing,
      secondary: const Icon(FluentIcons.paint_brush_24_regular),
      title: Text(localText(context, 'Clean translation', 'Terjemahan bersih')),
      subtitle: Text(
        possible
            ? localText(
                context,
                'Erases the original text and writes the translation in its '
                    'place',
                'Menghapus teks asli dan menulis terjemahan di tempatnya',
              )
            : localText(
                context,
                'Needs Google Cloud or AI Translate',
                'Butuh Google Cloud atau AI Translate',
              ),
      ),
      value: on,
      onChanged: possible
          ? (value) async {
              final setting = ref.read(pageCleanEnabledProvider.notifier);
              final state = ref.read(pageCleanModelProvider);
              if (!value ||
                  state == CleanModelState.ready ||
                  state == CleanModelState.downloading) {
                setting.update(value);
                return;
              }
              // The dialog downloads the model chosen.
              if (await chooseCleanModel(context) != null) setting.update(true);
            }
          : null,
    );
  }
}

/// What clean translation does with text over art.
enum CleanChoice { lama, migan, none }

/// Asks which drawing model clean translation uses: one sample picture,
/// cleaned the way of the row picked (hold it for the original), and rows
/// for LaMa, MI-GAN and, with [withNone], no model, where text over art
/// gets a label. A model is downloaded inside the dialog, which closes
/// once it is ready; it may be closed earlier and the download goes on.
/// Returns what was chosen, or null when cancelled. LaMa is offered only
/// on devices with memory enough for it.
Future<CleanChoice?> chooseCleanModel(
  BuildContext context, {
  bool withNone = true,
}) async {
  final lamaFits = await CleanModel.lamaFits;
  if (!context.mounted) return null;
  return showAppDialog<CleanChoice>(
    context: context,
    // A download may be running: it is closed with a button.
    barrierDismissible: false,
    builder: (context) =>
        _CleanModelDialog(withNone: withNone, lamaFits: lamaFits),
  );
}

class _CleanModelDialog extends ConsumerStatefulWidget {
  const _CleanModelDialog({required this.withNone, required this.lamaFits});

  final bool withNone;
  final bool lamaFits;

  @override
  ConsumerState<_CleanModelDialog> createState() => _CleanModelDialogState();
}

class _CleanModelDialogState extends ConsumerState<_CleanModelDialog> {
  late CleanChoice _selected;

  /// The model asked for with "Use", while it downloads or failed to.
  CleanChoice? _chosen;
  bool _failed = false;
  bool _original = false;

  /// The model in use before, from the settings row: back to it when the
  /// download of another is cancelled.
  CleanModel? _previous;

  static ImageProvider _sample(String name) =>
      AssetImage('assets/translation/clean-$name.jpg');

  static CleanModel _modelOf(CleanChoice choice) =>
      choice == CleanChoice.lama ? CleanModel.lama : CleanModel.migan;

  PageCleanModel get _model => ref.read(pageCleanModelProvider.notifier);

  @override
  void initState() {
    super.initState();
    final kind = _model.kind;
    final state = ref.read(pageCleanModelProvider);
    if (!widget.withNone) _previous = kind;
    final best = widget.lamaFits ? CleanChoice.lama : CleanChoice.migan;
    _selected = widget.withNone || (kind == CleanModel.lama && !widget.lamaFits)
        ? best
        : (kind == CleanModel.lama ? CleanChoice.lama : CleanChoice.migan);
    // Opened while it downloads: show that download.
    if (state == CleanModelState.downloading) {
      _chosen = _selected = kind == CleanModel.lama
          ? CleanChoice.lama
          : CleanChoice.migan;
    }
    ref.listenManual(pageCleanModelProvider, _changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    for (final name in ['original', 'lama', 'migan', 'label']) {
      unawaited(precacheImage(_sample(name), context));
    }
  }

  void _changed(CleanModelState? before, CleanModelState now) {
    final chosen = _chosen;
    if (chosen == null || !mounted) return;
    final kind = _modelOf(chosen);
    if (_model.kind != kind) return;
    switch (now) {
      case CleanModelState.ready:
        Navigator.pop(context, chosen);
      case CleanModelState.failed:
        setState(() => _failed = true);
      case CleanModelState.missing when before == CleanModelState.downloading:
        // Cancelled: choose again, with the model used before back.
        setState(() => _chosen = null);
        final previous = _previous;
        if (previous != null && previous != kind) {
          unawaited(_model.choose(previous, download: false));
        }
      default:
    }
  }

  void _use() {
    final choice = _selected;
    if (choice == CleanChoice.none) {
      Navigator.pop(context, choice);
      return;
    }
    final kind = _modelOf(choice);
    final state = ref.read(pageCleanModelProvider);
    if (_model.kind == kind && state == CleanModelState.ready) {
      Navigator.pop(context, choice);
      return;
    }
    setState(() {
      _chosen = choice;
      _failed = false;
    });
    unawaited(_model.choose(kind));
  }

  void _retry() {
    setState(() => _failed = false);
    unawaited(_model.download());
  }

  String _name(CleanChoice choice) => switch (choice) {
    CleanChoice.lama => CleanModel.lama.name,
    CleanChoice.migan => CleanModel.migan.name,
    CleanChoice.none => localText(context, 'No model', 'Tanpa model'),
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colorScheme;
    final text = context.theme.textTheme;
    final chosen = _chosen;
    final busy = chosen != null;
    final best = widget.lamaFits ? CleanChoice.lama : CleanChoice.migan;
    String tag(CleanChoice choice) =>
        !widget.withNone &&
            _modelOf(choice) == _previous &&
            choice != CleanChoice.none
        ? localText(context, ' · in use', ' · dipakai')
        : choice == best
        ? localText(context, ' · recommended', ' · disarankan')
        : '';
    final shown = _original
        ? 'original'
        : switch (_selected) {
            CleanChoice.lama => 'lama',
            CleanChoice.migan => 'migan',
            CleanChoice.none => 'label',
          };
    final small = text.bodySmall?.copyWith(color: colors.onSurfaceVariant);
    return AppDialogPanel(
      title: localText(context, 'Text over art', 'Teks di atas gambar'),
      subtitle: localText(
        context,
        'Plain bubbles are always cleaned. Choose how text over art is '
            'redrawn.',
        'Balon polos selalu dibersihkan. Pilih cara menggambar ulang teks '
            'di atas gambar.',
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Held down, the original: the difference is easy to see.
          GestureDetector(
            key: const ValueKey('clean-preview'),
            onTapDown: (_) => setState(() => _original = true),
            onTapUp: (_) => setState(() => _original = false),
            onTapCancel: () => setState(() => _original = false),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Stack(
                children: [
                  AspectRatio(
                    aspectRatio: 384 / 240,
                    child: Image(
                      image: _sample(shown),
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                    ),
                  ),
                  Positioned(
                    left: 8,
                    bottom: 8,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 3,
                        ),
                        child: Text(
                          _original
                              ? localText(context, 'Original', 'Asli')
                              : localText(
                                  context,
                                  'Hold to see the original',
                                  'Tahan untuk lihat asli',
                                ),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          _CleanChoiceRow(
            key: const ValueKey('clean-choice-lama'),
            title: _name(CleanChoice.lama),
            line: widget.lamaFits
                ? localText(context, 'Neatest', 'Paling rapi') +
                      tag(CleanChoice.lama)
                : localText(
                    context,
                    'Needs a device with 4 GB of memory',
                    'Butuh perangkat dengan memori 4 GB',
                  ),
            size: '${CleanModel.lama.sizeMb} MB',
            selected: _selected == CleanChoice.lama,
            onTap: widget.lamaFits && !busy
                ? () => setState(() => _selected = CleanChoice.lama)
                : null,
            dimmed: !widget.lamaFits,
          ),
          _CleanChoiceRow(
            key: const ValueKey('clean-choice-migan'),
            title: _name(CleanChoice.migan),
            line:
                localText(
                  context,
                  'Light, lines can smudge',
                  'Ringan, garis bisa buram',
                ) +
                tag(CleanChoice.migan),
            size: '${CleanModel.migan.sizeMb} MB',
            selected: _selected == CleanChoice.migan,
            onTap: busy
                ? null
                : () => setState(() => _selected = CleanChoice.migan),
          ),
          if (widget.withNone)
            _CleanChoiceRow(
              key: const ValueKey('clean-choice-plain'),
              title: _name(CleanChoice.none),
              line: localText(
                context,
                'Text gets a translation label',
                'Teks diberi label terjemahan',
              ),
              size: localText(context, 'No download', 'Tanpa unduhan'),
              selected: _selected == CleanChoice.none,
              onTap: busy
                  ? null
                  : () => setState(() => _selected = CleanChoice.none),
            ),
          const SizedBox(height: 8),
          Text(
            localText(
              context,
              'Runs on this device · delete it under Lettering',
              'Berjalan di perangkat · bisa dihapus di Huruf',
            ),
            style: small,
          ),
          if (busy) ...[
            const SizedBox(height: 16),
            if (_failed)
              Text(
                localText(
                  context,
                  'Not downloaded. Check the connection and try again.',
                  'Gagal mengunduh. Periksa koneksi lalu coba lagi.',
                ),
                style: TextStyle(color: colors.error),
              )
            else
              ValueListenableBuilder(
                valueListenable: PageCleanChannel.downloaded,
                builder: (context, done, _) {
                  final model = _modelOf(chosen);
                  final getting = done >= 1;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      LinearProgressIndicator(
                        value: done > 0 ? done.clamp(0, 1) : null,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        getting
                            ? model == CleanModel.lama
                                  ? localText(
                                      context,
                                      'Getting it ready… once only, about '
                                          '2 min',
                                      'Menyiapkan model… sekali saja, ±2 '
                                          'menit',
                                    )
                                  : localText(
                                      context,
                                      'Getting it ready…',
                                      'Menyiapkan model…',
                                    )
                            // No share yet while the bar runs on its own.
                            : done <= 0
                            ? localText(
                                context,
                                'Downloading ${model.name} · '
                                    '${model.sizeMb} MB',
                                'Mengunduh ${model.name} · '
                                    '${model.sizeMb} MB',
                              )
                            : localText(
                                context,
                                'Downloading ${model.name} · '
                                    '${(done * 100).round()}% of '
                                    '${model.sizeMb} MB',
                                'Mengunduh ${model.name} · '
                                    '${(done * 100).round()}% dari '
                                    '${model.sizeMb} MB',
                              ),
                        style: text.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        localText(
                          context,
                          'You can close this; it goes on in the background',
                          'Boleh ditutup, unduhan lanjut di latar',
                        ),
                        style: small,
                      ),
                    ],
                  );
                },
              ),
          ],
        ],
      ),
      actions: [
        if (!busy) ...[
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(localText(context, 'Cancel', 'Batal')),
          ),
          FilledButton(
            key: const ValueKey('clean-choice-use'),
            onPressed: _use,
            child: Text(
              _selected == CleanChoice.none
                  ? localText(context, 'Go without', 'Lanjut tanpa model')
                  : localText(
                      context,
                      'Use ${_name(_selected)}',
                      'Pakai ${_name(_selected)}',
                    ),
            ),
          ),
        ] else if (_failed) ...[
          TextButton(
            onPressed: () => Navigator.pop(context, chosen),
            child: Text(localText(context, 'Close', 'Tutup')),
          ),
          FilledButton(
            key: const ValueKey('clean-choice-retry'),
            onPressed: _retry,
            child: Text(localText(context, 'Try again', 'Coba lagi')),
          ),
        ] else ...[
          ValueListenableBuilder(
            valueListenable: PageCleanChannel.downloaded,
            builder: (context, done, _) => done >= 1
                ? const SizedBox.shrink()
                : TextButton(
                    key: const ValueKey('clean-choice-stop'),
                    style: TextButton.styleFrom(foregroundColor: colors.error),
                    onPressed: () => unawaited(_model.cancel()),
                    child: Text(
                      localText(context, 'Stop download', 'Batalkan unduhan'),
                    ),
                  ),
          ),
          OutlinedButton(
            key: const ValueKey('clean-choice-close'),
            onPressed: () => Navigator.pop(context, chosen),
            child: Text(localText(context, 'Close', 'Tutup')),
          ),
        ],
      ],
    );
  }
}

/// One row of the model list: a radio, the name with one short line, and
/// the size on the right.
class _CleanChoiceRow extends StatelessWidget {
  const _CleanChoiceRow({
    super.key,
    required this.title,
    required this.line,
    required this.size,
    required this.selected,
    required this.onTap,
    this.dimmed = false,
  });

  final String title;
  final String line;
  final String size;
  final bool selected;
  final VoidCallback? onTap;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colorScheme;
    final text = context.theme.textTheme;
    return Opacity(
      opacity: dimmed ? 0.5 : 1,
      child: Material(
        color: selected
            ? colors.primaryContainer.withValues(alpha: 0.45)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 10, 10, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  size: 22,
                  color: selected ? colors.primary : colors.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: text.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        line,
                        style: text.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  size,
                  style: text.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The drawing model clean translation uses for text over art: whether it
/// is here, its download as it happens (with a way to stop it), and a way
/// to delete it. Hidden while clean translation is off and nothing is here;
/// with [onlyWhenMissing] (the reader's sheet) also once it is ready.
class PageCleanModelTile extends ConsumerWidget {
  const PageCleanModelTile({super.key, this.onlyWhenMissing = false});

  final bool onlyWhenMissing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(pageCleanModelProvider);
    // The switch above, whether pages are being translated or not.
    final on =
        (ref.watch(pageCleanEnabledProvider) ?? false) &&
        (ref.watch(pageTranslationPossibleProvider) ?? false) &&
        ref.watch(pageCleanPossibleProvider);
    final model = ref.read(pageCleanModelProvider.notifier);
    final kind = model.kind;
    final here =
        state == CleanModelState.ready || state == CleanModelState.downloading;
    if (state == CleanModelState.checking ||
        !(on || here) ||
        (onlyWhenMissing && state == CleanModelState.ready)) {
      return const SizedBox.shrink();
    }
    final colors = context.theme.colorScheme;
    final size = '${kind.sizeMb} MB';
    final Widget subtitle;
    final Widget trailing;
    switch (state) {
      case CleanModelState.downloading:
        subtitle = ValueListenableBuilder(
          valueListenable: PageCleanChannel.downloaded,
          builder: (context, done, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: done > 0 && done < 1 ? done : null,
                borderRadius: BorderRadius.circular(4),
              ),
              const SizedBox(height: 6),
              Text(
                done < 1
                    ? localText(
                        context,
                        'Downloading ${(done * 100).round()}% of $size',
                        'Mengunduh ${(done * 100).round()}% dari $size',
                      )
                    : localText(
                        context,
                        'Getting it ready…',
                        'Menyiapkan model…',
                      ),
              ),
            ],
          ),
        );
        trailing = TextButton(
          key: const ValueKey('clean-model-cancel'),
          onPressed: () => unawaited(model.cancel()),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        );
      case CleanModelState.ready:
        subtitle = Text(
          localText(
            context,
            '$size on this device, redraws art behind text',
            '$size di perangkat ini, menggambar ulang latar di balik teks',
          ),
        );
        trailing = TextButton(
          key: const ValueKey('clean-model-delete'),
          style: TextButton.styleFrom(foregroundColor: colors.error),
          onPressed: () async {
            if (await _confirmDelete(context, kind)) {
              unawaited(model.delete());
            }
          },
          child: Text(localText(context, 'Delete', 'Hapus')),
        );
      case CleanModelState.failed:
        subtitle = Text(
          localText(
            context,
            'Not downloaded. Check the connection and try again.',
            'Gagal mengunduh. Periksa koneksi lalu coba lagi.',
          ),
          style: TextStyle(color: colors.error),
        );
        trailing = TextButton(
          key: const ValueKey('clean-model-download'),
          onPressed: () => unawaited(model.download()),
          child: Text(localText(context, 'Try again', 'Coba lagi')),
        );
      case CleanModelState.missing || CleanModelState.checking:
        subtitle = Text(
          localText(
            context,
            'Not downloaded: text over art gets a translation label',
            'Belum diunduh: teks di atas gambar diberi label terjemahan',
          ),
        );
        trailing = TextButton(
          key: const ValueKey('clean-model-download'),
          onPressed: () => unawaited(model.download()),
          child: Text(localText(context, 'Download $size', 'Unduh $size')),
        );
    }
    return ListTile(
      key: const ValueKey('clean-model'),
      leading: const Icon(FluentIcons.image_edit_24_regular),
      title: Text(
        localText(
          context,
          'Drawing model · ${kind.name}',
          'Model gambar · ${kind.name}',
        ),
      ),
      // Another model: tap the row.
      onTap: () => unawaited(chooseCleanModel(context, withNone: false)),
      subtitle: subtitle,
      trailing: trailing,
    );
  }
}

Future<bool> _confirmDelete(BuildContext context, CleanModel model) async =>
    await showAppDialog<bool>(
      context: context,
      builder: (context) => AppDialogPanel(
        title: localText(
          context,
          'Delete the drawing model?',
          'Hapus model gambar?',
        ),
        content: Text(
          localText(
            context,
            'Frees ${model.sizeMb} MB. Text over art gets a translation '
                'label until you download it again; plain bubbles stay clean.',
            'Mengosongkan ${model.sizeMb} MB. Teks di atas gambar diberi '
                'label terjemahan sampai model diunduh lagi; balon polos tetap '
                'bersih.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          FilledButton(
            key: const ValueKey('clean-model-delete-confirm'),
            style: FilledButton.styleFrom(
              backgroundColor: context.theme.colorScheme.error,
              foregroundColor: context.theme.colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(localText(context, 'Delete', 'Hapus')),
          ),
        ],
      ),
    ) ??
    false;

/// "Translate from" and "Translate to", each opening a list of languages.
class PageTranslationLanguageTiles extends ConsumerWidget {
  const PageTranslationLanguageTiles({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final available = ref.watch(pageTranslationPossibleProvider) ?? false;
    final source = ref.watch(pageTranslationSourceProvider);
    final target = ref.watch(pageTranslationTargetProvider);
    final followsApp = !translationTargets.containsKey(
      ref.watch(pageTranslationTargetChoiceProvider),
    );
    final targetName = translationTargets[target] ?? target;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          key: const ValueKey('translation-from'),
          enabled: available,
          leading: const Icon(FluentIcons.text_grammar_settings_24_regular),
          title: Text(localText(context, 'Translate from', 'Terjemahkan dari')),
          subtitle: Text(
            source == null
                ? _detectLabel(context)
                : translationTargets[source] ?? source,
          ),
          trailing: const Icon(FluentIcons.chevron_right_24_regular),
          onTap: () => _choose(context, ref, source: true),
        ),
        ListTile(
          key: const ValueKey('translation-to'),
          enabled: available,
          leading: const Icon(FluentIcons.local_language_24_regular),
          title: Text(localText(context, 'Translate to', 'Terjemahkan ke')),
          subtitle: Text(
            followsApp
                ? '$targetName · ${_appLanguageLabel(context)}'
                : targetName,
          ),
          trailing: const Icon(FluentIcons.chevron_right_24_regular),
          onTap: () => _choose(context, ref, source: false),
        ),
      ],
    );
  }

  static String _detectLabel(BuildContext context) =>
      localText(context, 'Detect automatically', 'Deteksi otomatis');

  static String _appLanguageLabel(BuildContext context) =>
      localText(context, 'App language', 'Bahasa aplikasi');

  Future<void> _choose(
    BuildContext context,
    WidgetRef ref, {
    required bool source,
  }) async {
    final current = source
        ? ref.read(pageTranslationSourceProvider)
        : switch (ref.read(pageTranslationTargetChoiceProvider)) {
            final String code when translationTargets.containsKey(code) => code,
            _ => null,
          };
    final appTarget = defaultTranslationTarget(
      ref.read(l10nProvider) ?? PlatformDispatcher.instance.locale,
    );
    final other = source
        ? ref.read(pageTranslationTargetProvider)
        : ref.read(pageTranslationSourceProvider);
    // A record, so "detect" / "app language" (null) differs from a dismiss.
    final chosen = await showAppBottomSheet<(String?,)>(
      context: context,
      builder: (sheet) {
        final check = Icon(
          FluentIcons.checkmark_24_regular,
          color: sheet.theme.colorScheme.primary,
        );
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppSheetHeader(
              title: source
                  ? localText(sheet, 'Translate from', 'Terjemahkan dari')
                  : localText(sheet, 'Translate to', 'Terjemahkan ke'),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: EdgeInsets.only(
                  bottom: MediaQuery.paddingOf(sheet).bottom + 8,
                ),
                children: [
                  ListTile(
                    title: Text(
                      source ? _detectLabel(sheet) : _appLanguageLabel(sheet),
                    ),
                    subtitle: Text(
                      source
                          ? localText(
                              sheet,
                              'Recommended. Each page is checked on its own.',
                              'Disarankan. Bahasa tiap halaman dikenali '
                                  'sendiri.',
                            )
                          : translationTargets[appTarget] ?? appTarget,
                    ),
                    trailing: current == null ? check : null,
                    onTap: () => Navigator.pop(sheet, (null,)),
                  ),
                  const Divider(indent: 16, endIndent: 16),
                  for (final MapEntry(:key, :value)
                      in translationTargets.entries)
                    ListTile(
                      title: Text(value),
                      // Translating a language into itself does nothing:
                      // say so rather than leave the pages untouched.
                      subtitle: key == other
                          ? Text(
                              source
                                  ? localText(
                                      sheet,
                                      'Same as the language you translate to',
                                      'Sama dengan bahasa tujuan',
                                    )
                                  : localText(
                                      sheet,
                                      'Same as the language you translate from',
                                      'Sama dengan bahasa asal',
                                    ),
                            )
                          : null,
                      trailing: key == current ? check : null,
                      onTap: () => Navigator.pop(sheet, (key,)),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
    if (chosen == null) return;
    final (code,) = chosen;
    if (source) {
      ref.read(pageTranslationSourceChoiceProvider.notifier).update(code);
    } else {
      ref.read(pageTranslationTargetChoiceProvider.notifier).update(code);
    }
    ref.read(pageTranslationServiceProvider).resetFailures();
  }
}

/// Which translator is used: Apple Translation on the device, or AI
/// Translate with the person's own key. Laid out like Sync's methods.
class PageTranslationEngineTiles extends ConsumerWidget {
  const PageTranslationEngineTiles({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.theme.colorScheme;
    final capabilities = ref.watch(pageTranslationCapabilitiesProvider).value;
    final apple = capabilities?.translate ?? false;
    final config = ref.watch(aiTranslateConfigProvider);
    final aiChosen = ref.watch(pageTranslationAiProvider) != null;
    final google = ref.watch(googleCloudConfigProvider);
    final googleChosen = ref.watch(pageTranslationGoogleProvider) != null;
    final appleChosen = !aiChosen && !googleChosen;
    void choose(String engine) =>
        ref.read(pageTranslationEngineProvider.notifier).update(engine);

    Widget radio(bool on, bool enabled) => Icon(
      on
          ? Icons.radio_button_checked_rounded
          : Icons.radio_button_unchecked_rounded,
      color: on
          ? colors.primary
          : colors.onSurfaceVariant.withValues(alpha: enabled ? 1 : 0.4),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          inMutuallyExclusiveGroup: true,
          checked: appleChosen,
          child: ListTile(
            key: const ValueKey('translation-apple'),
            enabled: apple,
            leading: radio(appleChosen && apple, apple),
            title: const Text('Apple Translation'),
            subtitle: Text(
              apple || capabilities == null
                  ? localText(
                      context,
                      'On this device, free, offline',
                      'Di perangkat ini, gratis, offline',
                    )
                  : localText(
                      context,
                      'Needs iOS 18 or later.',
                      'Butuh iOS 18 atau lebih baru.',
                    ),
            ),
            onTap: () => choose('apple'),
          ),
        ),
        Semantics(
          inMutuallyExclusiveGroup: true,
          checked: googleChosen,
          child: ListTile(
            key: const ValueKey('translation-google'),
            leading: radio(googleChosen, true),
            title: const Text('Google Cloud'),
            subtitle: Text(
              localText(
                context,
                'Cloud Vision + Translation, with your own key',
                'Cloud Vision + Translation, dengan key milikmu',
              ),
            ),
            trailing: TextButton(
              key: const ValueKey('translation-google-setup'),
              onPressed: () => openGoogleCloudSetup(context),
              child: Text(
                google == null
                    ? localText(context, 'Set up', 'Atur')
                    : localText(context, 'Edit', 'Ubah'),
              ),
            ),
            onTap: () => google == null
                ? openGoogleCloudSetup(context)
                : choose('google'),
          ),
        ),
        Semantics(
          inMutuallyExclusiveGroup: true,
          checked: aiChosen,
          child: ListTile(
            key: const ValueKey('translation-ai'),
            leading: radio(aiChosen, true),
            title: const Text('AI Translate'),
            subtitle: Text(
              config == null
                  ? localText(
                      context,
                      'ChatGPT, Claude, Gemini and more, with your own key',
                      'ChatGPT, Claude, Gemini dll., dengan key milikmu',
                    )
                  : '${config.provider == AiProvider.custom ? Uri.tryParse(config.baseUrl)?.host ?? config.baseUrl : config.provider.name} · ${config.model}',
            ),
            trailing: TextButton(
              key: const ValueKey('translation-ai-setup'),
              onPressed: () => openAiTranslateSetup(context),
              child: Text(
                config == null
                    ? localText(context, 'Set up', 'Atur')
                    : localText(context, 'Edit', 'Ubah'),
              ),
            ),
            onTap: () =>
                config == null ? openAiTranslateSetup(context) : choose('ai'),
          ),
        ),
      ],
    );
  }
}

/// The reader's Translate button: on or off, the languages, the original
/// for a moment, and a way to every translation setting.
Future<void> showPageTranslationSheet(
  BuildContext context, {
  required VoidCallback onAllSettings,
}) => showAppBottomSheet<void>(
  context: context,
  builder: (sheet) => _PageTranslationSheet(
    onAllSettings: () {
      Navigator.pop(sheet);
      onAllSettings();
    },
  ),
);

class _PageTranslationSheet extends ConsumerWidget {
  const _PageTranslationSheet({required this.onAllSettings});

  final VoidCallback onAllSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final possible = ref.watch(pageTranslationPossibleProvider);
    final active = ref.watch(pageTranslationActiveProvider);
    final showingOriginal = ref.watch(pageTranslationShowOriginalProvider);
    return SingleChildScrollView(
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSheetHeader(
            title: localText(context, 'Translation', 'Terjemahan'),
          ),
          if (possible == false)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                localText(
                  context,
                  'Translating pages needs iOS 18, or Google Cloud or AI '
                      'Translate set up in all translation settings.',
                  'Menerjemahkan halaman butuh iOS 18, atau Google Cloud atau '
                      'AI Translate yang diatur di semua pengaturan terjemahan.',
                ),
                style: TextStyle(color: context.theme.colorScheme.error),
              ),
            ),
          const PageTranslationSwitchTile(showSubtitle: false),
          const PageTranslationLanguageTiles(),
          // While reading: the drawing model's download, or that it is
          // missing, so text over art left with a label is explained.
          if (active) const PageCleanModelTile(onlyWhenMissing: true),
          if (active)
            CompactSwitchListTile(
              key: const ValueKey('translation-show-original'),
              controlAffinity: ListTileControlAffinity.trailing,
              secondary: const Icon(FluentIcons.eye_24_regular),
              title: Text(
                localText(context, 'Show original', 'Tampilkan teks asli'),
              ),
              subtitle: Text(
                localText(
                  context,
                  'Hides the translations on every page until you turn '
                      'this off. Long press a page for that page only.',
                  'Menyembunyikan terjemahan di semua halaman sampai ini '
                      'dimatikan. Tahan halaman untuk halaman itu saja.',
                ),
              ),
              value: showingOriginal,
              onChanged: (_) => ref
                  .read(pageTranslationShowOriginalProvider.notifier)
                  .toggle(),
            ),
          const Divider(indent: 16, endIndent: 16),
          ListTile(
            key: const ValueKey('translation-all-settings'),
            leading: const Icon(FluentIcons.settings_24_regular),
            title: Text(
              localText(
                context,
                'All translation settings',
                'Semua pengaturan terjemahan',
              ),
            ),
            trailing: const Icon(FluentIcons.chevron_right_24_regular),
            onTap: onAllSettings,
          ),
        ],
      ),
    );
  }
}
