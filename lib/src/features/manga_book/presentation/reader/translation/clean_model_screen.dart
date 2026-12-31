// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../routes/navigation.dart';
import '../../../../../routes/router_config.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/platform/platform_runtime.dart';
import '../../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../../../widgets/desktop/desktop_top_bar.dart';
import '../../../../../widgets/ios/scroll_under_scaffold.dart';
import '../../../../../widgets/shell/detail_navigation_shell_screen.dart';
import '../../../../local_collection/presentation/local_ui.dart';
import '../../../../settings/widgets/settings_group_card/settings_group_card.dart';
import 'page_clean.dart';

/// What clean translation does with text over art.
enum CleanChoice { none, migan, lama }

/// Settings › Translation › Lettering › Drawing model: which drawing model
/// clean translation uses, on a page of its own. With [turnOn] (from the
/// Clean translation switch) the choice also turns clean translation on.
Future<void> openCleanModelChoice(
  BuildContext context, {
  bool turnOn = false,
}) => openDetailOnce(context, CleanModelScreen, () async {
  final lamaFits = await CleanModel.lamaFits;
  return AppPageRoute<void>(
    builder: (_) => CleanModelScreen(turnOn: turnOn, lamaFits: lamaFits),
  );
});

/// One sample picture, cleaned the way of the row picked (held down, the
/// original), and rows for no model, MI-GAN and LaMa. A model is
/// downloaded on this page, which closes once it is ready; it may be left
/// earlier and the download goes on. No model deletes a model that is
/// here. LaMa is offered only on devices with memory enough for it.
class CleanModelScreen extends ConsumerStatefulWidget {
  const CleanModelScreen({
    super.key,
    this.turnOn = false,
    required this.lamaFits,
  });

  final bool turnOn;
  final bool lamaFits;

  @override
  ConsumerState<CleanModelScreen> createState() => _CleanModelScreenState();
}

class _CleanModelScreenState extends ConsumerState<CleanModelScreen> {
  late CleanChoice _selected;

  /// What is used now, from the settings row; null when turning clean on.
  CleanChoice? _inUse;

  /// The model asked for with "Use", while it downloads or failed to.
  CleanChoice? _chosen;
  bool _failed = false;
  bool _original = false;

  static ImageProvider _sample(String name) =>
      AssetImage('assets/translation/clean-$name.jpg');

  static CleanModel _modelOf(CleanChoice choice) =>
      choice == CleanChoice.lama ? CleanModel.lama : CleanModel.migan;

  static CleanChoice _choiceOf(CleanModel model) =>
      model == CleanModel.lama ? CleanChoice.lama : CleanChoice.migan;

  PageCleanModel get _model => ref.read(pageCleanModelProvider.notifier);

  /// LaMa where it runs on the Neural Engine. Android has only the
  /// processor for it, and a page can take a minute.
  CleanChoice get _best => widget.lamaFits && !isAndroidRuntime
      ? CleanChoice.lama
      : CleanChoice.migan;

  @override
  void initState() {
    super.initState();
    final kind = _model.kind;
    final state = ref.read(pageCleanModelProvider);
    if (!widget.turnOn) {
      _inUse = state == CleanModelState.ready
          ? _choiceOf(kind)
          : CleanChoice.none;
    }
    _selected = _inUse ?? _best;
    if (_selected == CleanChoice.lama && !widget.lamaFits) _selected = _best;
    // Opened while it downloads: show that download.
    if (state == CleanModelState.downloading) {
      _chosen = _selected = _choiceOf(kind);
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

  void _setClean(bool on) =>
      ref.read(pageCleanEnabledProvider.notifier).update(on);

  void _changed(CleanModelState? before, CleanModelState now) {
    final chosen = _chosen;
    if (chosen == null || !mounted) return;
    final kind = _modelOf(chosen);
    if (_model.kind != kind) return;
    switch (now) {
      case CleanModelState.ready:
        Navigator.maybePop(context);
      case CleanModelState.failed:
        setState(() => _failed = true);
      case CleanModelState.missing when before == CleanModelState.downloading:
        // Stopped: choose again. Turning clean on waits for a choice; from
        // the settings row the model used before comes back.
        setState(() => _chosen = null);
        if (widget.turnOn) _setClean(false);
        final inUse = _inUse;
        if (inUse != null && inUse != CleanChoice.none && inUse != chosen) {
          unawaited(_model.choose(_modelOf(inUse), download: false));
        }
      default:
    }
  }

  void _use() {
    final choice = _selected;
    final state = ref.read(pageCleanModelProvider);
    if (widget.turnOn) _setClean(true);
    if (choice == CleanChoice.none) {
      // Text over art gets a label: a model here is not needed any more.
      if (state == CleanModelState.downloading) unawaited(_model.cancel());
      if (state == CleanModelState.ready) unawaited(_model.delete());
      Navigator.maybePop(context);
      return;
    }
    final kind = _modelOf(choice);
    if (_model.kind == kind && state == CleanModelState.ready) {
      Navigator.maybePop(context);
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
    final small = text.bodySmall?.copyWith(color: colors.onSurfaceVariant);
    final busy = _chosen != null;
    final ios = settingsUseIOSGroups(context);
    final note = localText(
      context,
      'Models run on this device and can be deleted here or under Lettering.',
      'Model berjalan di perangkat ini dan bisa dihapus di sini atau di '
          'bagian Huruf.',
    );
    String tag(CleanChoice choice) => choice == _inUse
        ? localText(context, ' · in use', ' · dipakai')
        : choice == _best
        ? localText(context, ' · recommended', ' · disarankan')
        : '';
    final shown = _original
        ? 'original'
        : switch (_selected) {
            CleanChoice.lama => 'lama',
            CleanChoice.migan => 'migan',
            CleanChoice.none => 'label',
          };

    Widget row(
      CleanChoice choice, {
      required String line,
      required String size,
      bool enabled = true,
    }) {
      final selected = _selected == choice;
      return ListTile(
        key: ValueKey('clean-choice-${choice.name}'),
        enabled: enabled,
        leading: Icon(
          selected
              ? Icons.radio_button_checked_rounded
              : Icons.radio_button_off_rounded,
          color: selected && enabled ? colors.primary : null,
        ),
        title: Text(_name(choice)),
        subtitle: Text(line),
        trailing: Text(size, style: small),
        onTap: busy ? null : () => setState(() => _selected = choice),
      );
    }

    final title = Text(
      localText(context, 'Text over art', 'Teks di atas gambar'),
    );
    final topBar = pageShowsMergedTopBar(context);
    final scaffold = ScrollUnderScaffold(
      appBar: topBar ? null : detailNavigationAppBar(context, title: title),
      body: Center(
        child: ConstrainedBox(
          constraints: settingsPageConstraints(context),
          // Short: built whole, so every row is there at once.
          child: SingleChildScrollView(
            padding:
                settingsPagePadding(context) ??
                EdgeInsets.only(
                  top: topBar ? 0 : ScrollUnderScaffold.barBottomOf(context),
                ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    4,
                    16,
                    12,
                  ).onDesktopPageLine(context),
                  child: Text(
                    localText(
                      context,
                      'Plain bubbles are always cleaned. Choose how text over '
                          'art is redrawn.',
                      'Balon polos selalu dibersihkan. Pilih cara menggambar '
                          'ulang teks di atas gambar.',
                    ),
                    style: text.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: 12,
                  ).onDesktopPageLine(context),
                  // Held down, the original: the difference is easy to see.
                  child: GestureDetector(
                    key: const ValueKey('clean-preview'),
                    onTapDown: (_) => setState(() => _original = true),
                    onTapUp: (_) => setState(() => _original = false),
                    onTapCancel: () => setState(() => _original = false),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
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
                            left: 10,
                            bottom: 10,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.65),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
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
                ),
                const SizedBox(height: 16),
                SettingsGroupCard(
                  children: [
                    row(
                      CleanChoice.none,
                      line:
                          localText(
                            context,
                            'Text gets a translation label',
                            'Teks diberi label terjemahan',
                          ) +
                          tag(CleanChoice.none),
                      size: localText(context, 'No download', 'Tanpa unduhan'),
                    ),
                    row(
                      CleanChoice.migan,
                      line:
                          localText(
                            context,
                            'Light, lines can smudge',
                            'Ringan, garis bisa buram',
                          ) +
                          tag(CleanChoice.migan),
                      size: '${CleanModel.migan.sizeMb} MB',
                    ),
                    row(
                      CleanChoice.lama,
                      line: widget.lamaFits
                          ? localText(context, 'Neatest', 'Paling rapi') +
                                tag(CleanChoice.lama)
                          : localText(
                              context,
                              'Needs a device with 4 GB of memory',
                              'Butuh perangkat dengan memori 4 GB',
                            ),
                      size: '${CleanModel.lama.sizeMb} MB',
                      enabled: widget.lamaFits,
                    ),
                  ],
                ),
                if (ios) ...[
                  SettingsGroupFooter(note),
                  const SizedBox(height: 24),
                ] else
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      10,
                      16,
                      24,
                    ).onDesktopPageLine(context),
                    child: Text(note, style: small),
                  ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: settingsPageConstraints(context),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                8,
                20,
                12,
              ).onDesktopPageLine(context),
              child: _bottom(context, small),
            ),
          ),
        ),
      ),
    );
    return titleTopBarSlot(
      topBar: topBar,
      leading: detailNavigationBackButton(context),
      title: title,
      child: scaffold,
    );
  }

  /// "Use", or the download as it happens, at the foot of the page.
  Widget _bottom(BuildContext context, TextStyle? small) {
    final colors = context.theme.colorScheme;
    final text = context.theme.textTheme;
    final chosen = _chosen;
    final close = OutlinedButton(
      key: const ValueKey('clean-choice-close'),
      onPressed: () => Navigator.maybePop(context),
      child: Text(localText(context, 'Close', 'Tutup')),
    );
    if (chosen == null) {
      return FilledButton(
        key: const ValueKey('clean-choice-use'),
        // iOS: the round, flat button of the other Settings pages.
        style: settingsUseIOSGroups(context)
            ? FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                shape: const StadiumBorder(),
                textStyle: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
                elevation: 0,
              )
            : FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        onPressed: _use,
        child: Text(
          _selected == CleanChoice.none
              ? localText(context, 'Go without a model', 'Pakai tanpa model')
              : localText(
                  context,
                  'Use ${_name(_selected)}',
                  'Pakai ${_name(_selected)}',
                ),
        ),
      );
    }
    if (_failed) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            localText(
              context,
              'Not downloaded. Check the connection and try again.',
              'Gagal mengunduh. Periksa koneksi lalu coba lagi.',
            ),
            style: TextStyle(color: colors.error),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              close,
              const SizedBox(width: 8),
              FilledButton(
                key: const ValueKey('clean-choice-retry'),
                onPressed: _retry,
                child: Text(localText(context, 'Try again', 'Coba lagi')),
              ),
            ],
          ),
        ],
      );
    }
    final model = _modelOf(chosen);
    return ValueListenableBuilder(
      valueListenable: PageCleanChannel.downloaded,
      builder: (context, done, _) {
        final getting = done >= 1;
        final percent = (done * 100).round();
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
                            'Getting it ready… once only, about 2 min',
                            'Menyiapkan model… sekali saja, ±2 menit',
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
                      'Downloading ${model.name} · ${model.sizeMb} MB',
                      'Mengunduh ${model.name} · ${model.sizeMb} MB',
                    )
                  : localText(
                      context,
                      'Downloading ${model.name} · $percent% of '
                          '${model.sizeMb} MB',
                      'Mengunduh ${model.name} · $percent% dari '
                          '${model.sizeMb} MB',
                    ),
              style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 2),
            Text(
              localText(
                context,
                'You can leave this page; it goes on in the background',
                'Boleh ditinggal, unduhan lanjut di latar',
              ),
              style: small,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                if (!getting)
                  TextButton(
                    key: const ValueKey('clean-choice-stop'),
                    style: TextButton.styleFrom(foregroundColor: colors.error),
                    onPressed: () => unawaited(_model.cancel()),
                    child: Text(
                      localText(context, 'Stop download', 'Batalkan unduhan'),
                    ),
                  ),
                const Spacer(),
                close,
              ],
            ),
          ],
        );
      },
    );
  }
}
