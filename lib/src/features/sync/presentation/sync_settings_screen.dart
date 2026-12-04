import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../routes/router_config.dart';
import '../../../utils/motion/reduce_motion.dart';
import '../../../utils/power/low_power_mode.dart';
import '../../../widgets/popup_widgets/app_dialog.dart';
import '../../local_collection/data/local_collection_providers.dart';
import '../../local_collection/presentation/local_ui.dart';
import '../../security/security_settings_screen.dart';
import '../../settings/widgets/settings_group_card/settings_group_card.dart';
import '../controller/sync_controller.dart';
import '../data/sync_journal.dart';
import '../data/sync_state_store.dart';
import '../domain/diagram/sync_methods.dart';
import '../domain/diagram/sync_scene.dart';
import '../domain/sync_change.dart';
import '../domain/sync_method.dart';
import 'diagram/sync_explainer.dart';
import 'disconnect_dialog.dart';
import 'extension_suggestions.dart';
import 'move_to_server_sheet.dart';
import 'suwayomi_connect_flow.dart';
import 'suwayomi_detail_screen.dart';
import 'sync_faq.dart';
import 'sync_hero_card.dart';
import 'sync_method_list.dart';

void openSyncSettings(BuildContext context) => unawaited(
  detailNavigator(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const SyncSettingsScreen())),
);

/// Series in the Local library, and how many of them the server holds too
/// (null while none is connected), counted again after each sync. Counted
/// together, so the page never shows one without the other.
final syncLibrarySizesProvider =
    FutureProvider.autoDispose<({int library, int? server})>((ref) async {
      final overview = ref.watch(syncControllerProvider);
      final services = await ref.watch(localCollectionServicesProvider.future);
      final series = await services.catalog.list();
      final library = series.where((item) => item.inLibrary).length;
      if (overview.method != SyncMethod.suwayomi) {
        return (library: library, server: null);
      }
      final linked = {
        for (final link in await SyncJournal(
          services.catalog,
        ).links('suwayomi'))
          if (link.kind == SyncLinkKind.series) link.localKey,
      };
      final shared = (await services.catalog.syncSeries()).where(
        (series) => series.inLibrary && linked.contains(series.id),
      );
      return (library: library, server: shared.length);
    });

/// More → Sync (design 3.2): the live diagram, the methods, and FAQ.
class SyncSettingsScreen extends ConsumerStatefulWidget {
  const SyncSettingsScreen({super.key, this.debugPreview = kDebugMode});

  /// Shows the menu that fakes every scene, until the engine exists.
  final bool debugPreview;

  @override
  ConsumerState<SyncSettingsScreen> createState() => _SyncSettingsScreenState();
}

class _SyncSettingsScreenState extends ConsumerState<SyncSettingsScreen> {
  final _explainer = SyncExplainer();
  bool _celebrate = false;
  Timer? _celebrateTimer;

  @override
  void initState() {
    super.initState();
    final store = ref.read(syncStateStoreProvider);
    if (!store.explainerSeen) {
      unawaited(store.setExplainerSeen());
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _playExplainer();
      });
    }
  }

  @override
  void dispose() {
    _celebrateTimer?.cancel();
    _explainer.dispose();
    super.dispose();
  }

  void _playExplainer() => _explainer.start(manual: context.reduceMotion);

  void _celebrateFirstSync() {
    if (!mounted) return;
    setState(() => _celebrate = true);
    _celebrateTimer?.cancel();
    _celebrateTimer = Timer(const Duration(milliseconds: 2600), () {
      if (mounted) setState(() => _celebrate = false);
    });
  }

  Future<void> _resumeOrDisconnect(
    SyncOverview overview,
    SyncController controller,
  ) async {
    final choice = await _confirmResume(context, overview);
    if (choice == _PausedChoice.resume) {
      unawaited(controller.setPaused(false));
    } else if (choice == _PausedChoice.disconnect && mounted) {
      await showDisconnectDialog(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final overview = ref.watch(syncControllerProvider);
    final sizes = ref.watch(syncLibrarySizesProvider).value;
    final apart =
        overview.method == SyncMethod.suwayomi &&
        !ref.watch(syncStateStoreProvider).keeps(KeepOnIphone.library);
    final scene = overview.scene(
      librarySize: sizes?.library ?? 0,
      serverSize: sizes?.server,
      apart: apart,
    );
    final previewing = overview.preview != null;
    final controller = ref.read(syncControllerProvider.notifier);
    final downloads = ref.watch(downloadsTargetProvider);
    final suwayomi = !previewing && overview.method == SyncMethod.suwayomi;
    return SettingsListPage(
      title: localText(context, 'Sync', 'Sinkronisasi'),
      actions: [
        IconButton(
          tooltip: localText(
            context,
            'Play how it works',
            'Putar penjelasan cara kerja',
          ),
          icon: const Icon(Icons.help_outline_rounded),
          onPressed: _playExplainer,
        ),
      ],
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: SyncHeroCard(
            scene: scene,
            explainer: _explainer,
            lowPower: ref.watch(lowPowerModeProvider),
            stale: overview.isStale(DateTime.now()),
            lastSuccessAt: previewing
                ? DateTime.now().subtract(const Duration(days: 9))
                : scene.figures.lastSuccessAt,
            celebrate: _celebrate,
            downloadsAt: suwayomi
                ? switch (downloads) {
                    DownloadsTarget.server => (
                      en: 'on the server',
                      id: 'di server',
                    ),
                    DownloadsTarget.iphone => (
                      en: 'on this iPhone',
                      id: 'di iPhone ini',
                    ),
                    DownloadsTarget.both => (en: 'on both', id: 'di keduanya'),
                  }
                : null,
            cta: !previewing && overview.paused ? SyncCta.resume : null,
            // The preview plays what the action would do.
            onPrimary: previewing
                ? () => controller.playPreviewRun(
                    onFirstSync: _celebrateFirstSync,
                  )
                : overview.paused
                ? () => _resumeOrDisconnect(overview, controller)
                : switch (scene.cta) {
                    SyncCta.connect ||
                    SyncCta.signIn => () => openSuwayomiConnect(context),
                    SyncCta.syncNow ||
                    SyncCta.retry => () => unawaited(controller.syncNow()),
                    _ => null,
                  },
          ),
        ),
        // Downloads kept on this iPhone by choice aren't offered to move.
        if (suwayomi && downloads == DownloadsTarget.server)
          const MoveToServerCard(),
        SettingsGroupHeading(label: localText(context, 'Method', 'Metode')),
        SyncMethodList(
          selected: (overview.preview?.method ?? overview.methodSpec.kind),
          serverAddress: overview.serverAddress,
          paused: overview.paused,
          onSelect: previewing
              ? (kind) => controller.setPreview(
                  SyncPreview(kind, syncMethods[kind]!.defaultStatus),
                )
              : (kind) async {
                  if (kind == SyncMethodKind.local) {
                    if (overview.methodSpec.kind != SyncMethodKind.local &&
                        await _confirmPause(context)) {
                      await controller.setPaused(true);
                    }
                    return;
                  }
                  if (kind != SyncMethodKind.suwayomi) return;
                  if (overview.paused) {
                    return _resumeOrDisconnect(overview, controller);
                  }
                  if (overview.methodSpec.kind == SyncMethodKind.local) {
                    if (context.mounted) {
                      unawaited(openSuwayomiConnect(context));
                    }
                    return;
                  }
                  if (!context.mounted) return;
                  unawaited(
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (detail) => SuwayomiDetailScreen(
                          onDisconnect: () async {
                            if (await showDisconnectDialog(detail) &&
                                detail.mounted) {
                              Navigator.of(detail).pop();
                            }
                          },
                        ),
                      ),
                    ),
                  );
                },
        ),
        if (!previewing && overview.method == SyncMethod.suwayomi)
          const ExtensionSuggestionsSection(),
        SettingsGroupHeading(
          label: localText(context, 'Common questions', 'Pertanyaan umum'),
        ),
        const SyncFaq(),
        if (widget.debugPreview) ...[
          const SettingsGroupHeading(label: 'Preview (debug)'),
          _DebugPreview(overview: overview, controller: controller),
        ],
      ],
    );
  }
}

/// Debug builds only: pick any method and status, since the engine that
/// sets them arrives later.
class _DebugPreview extends StatelessWidget {
  const _DebugPreview({required this.overview, required this.controller});

  final SyncOverview overview;
  final SyncController controller;

  @override
  Widget build(BuildContext context) {
    final preview = overview.preview;
    final method = syncMethods[preview?.method ?? overview.methodSpec.kind]!;
    return SettingsGroupCard(
      children: [
        SwitchListTile(
          title: const Text('Fake status'),
          value: preview != null,
          onChanged: (on) => controller.setPreview(
            on ? SyncPreview(method.kind, method.defaultStatus) : null,
          ),
        ),
        if (preview != null) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final kind in SyncMethodKind.values)
                  ChoiceChip(
                    label: Text(syncCopy(context, syncMethods[kind]!.name)),
                    selected: preview.method == kind,
                    onSelected: (_) => controller.setPreview(
                      SyncPreview(kind, syncMethods[kind]!.defaultStatus),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final status in method.statuses)
                  ChoiceChip(
                    label: Text(status.name),
                    selected: preview.status == status,
                    onSelected: (_) => controller.setPreview(
                      SyncPreview(method.kind, status, stale: preview.stale),
                    ),
                  ),
              ],
            ),
          ),
          if (method.statuses.contains(SyncStatusKind.waiting))
            SwitchListTile(
              title: const Text('Waiting for over 7 days'),
              value: preview.stale,
              onChanged: (stale) => controller.setPreview(
                SyncPreview(method.kind, SyncStatusKind.waiting, stale: stale),
              ),
            ),
        ],
      ],
    );
  }
}

Future<bool> _confirmPause(BuildContext context) => localConfirm(
  context,
  localText(context, 'Turn sync off?', 'Matikan sinkronisasi?'),
  localText(
    context,
    'Your library, progress and downloads stay on this iPhone, and Kuchie '
        "stops talking to the server. The server is kept: tap Suwayomi "
        'to turn sync on again. Series read through the server wait until '
        'then.',
    'Library, progres, dan unduhan tetap di iPhone, dan Kuchie berhenti '
        'menghubungi server. Server tetap diingat: ketuk Suwayomi '
        'untuk menyalakan lagi. Series yang dibaca lewat server menunggu '
        'sampai saat itu.',
  ),
);

enum _PausedChoice { resume, disconnect }

/// Paused: turn sync back on, or let go of the server for good.
Future<_PausedChoice?> _confirmResume(
  BuildContext context,
  SyncOverview overview,
) => showAppDialog<_PausedChoice>(
  context: context,
  builder: (dialog) => AppDialogPanel(
    title: localText(dialog, 'Turn sync on?', 'Nyalakan sinkronisasi?'),
    content: Text(
      localText(
        dialog,
        'Syncs with ${overview.serverAddress ?? 'the server'} again. What '
            'changed meanwhile on either side is combined. Or disconnect to '
            'stop using this server.',
        'Sinkron lagi dengan ${overview.serverAddress ?? 'server'}. '
            'Perubahan di kedua sisi selama dijeda digabungkan. Atau putuskan '
            'untuk berhenti memakai server ini.',
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(dialog),
        child: Text(MaterialLocalizations.of(dialog).cancelButtonLabel),
      ),
      TextButton(
        onPressed: () => Navigator.pop(dialog, _PausedChoice.disconnect),
        child: Text(localText(dialog, 'Disconnect', 'Putuskan')),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(dialog, _PausedChoice.resume),
        child: Text(localText(dialog, 'Turn on', 'Nyalakan')),
      ),
    ],
  ),
);
