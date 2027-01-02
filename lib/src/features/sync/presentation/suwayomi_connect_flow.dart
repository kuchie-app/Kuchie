import 'dart:async';
import 'dart:math' as math;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../global_providers/global_providers.dart';
import '../../../routes/navigation.dart';
import '../../../routes/router_config.dart';
import '../../../utils/device_name.dart';
import '../../../utils/extensions/custom_extensions.dart';
import '../../../utils/motion/motion_tier.dart';
import '../../../widgets/compact_switch.dart';
import '../../../widgets/desktop/desktop_page_frame.dart';
import '../../../widgets/desktop/desktop_top_bar.dart';
import '../../../widgets/ios/scroll_under_scaffold.dart';
import '../../../widgets/popup_widgets/app_dialog.dart';
import '../../../widgets/shell/detail_navigation_shell_screen.dart';
import '../../local_collection/presentation/local_ui.dart';
import '../../offline/data/background/background_download_controller_shim.dart';
import '../../onboarding/presentation/onboarding_screen.dart';
import '../../settings/widgets/settings_group_card/settings_group_card.dart';
import '../controller/connect_analysis.dart';
import '../controller/extension_sync.dart';
import '../controller/server_mirror.dart';
import '../controller/server_mode.dart';
import '../controller/sync_controller.dart';
import '../controller/sync_disconnect.dart';
import '../controller/sync_library_sizes.dart';
import '../controller/sync_scheduler.dart';
import '../data/suwayomi/suwayomi_reachability.dart';
import '../data/sync_state_store.dart';
import '../domain/sync_status.dart';
import 'connect_ios_parts.dart';
import 'connect_stage.dart';
import 'scarf_link.dart';
import 'sync_step_list.dart';

/// Opens the Suwayomi connect flow; it returns the saved choice.
Future<ConnectChoice?> openSuwayomiConnect(BuildContext context) =>
    Navigator.of(context).push(
      AppPageRoute<ConnectChoice>(builder: (_) => const SuwayomiConnectFlow()),
    );

const _prefix = 'sync.connect';
const _signedInKey = '$_prefix.signedIn';

Future<void> _finishSyncSignIn(
  WidgetRef ref,
  Future<void> Function() signIn,
) async {
  final preferences = ref.read(sharedPreferencesProvider);
  await ref.read(backgroundDownloadControllerProvider).changeIdentity(() async {
    await signIn();
    await preferences.setBool(_signedInKey, true);
    await preferences.setString('$_prefix.pendingProbe', '');
    await preferences.setBool('$_prefix.advanceAfterProbe', false);
  });
}

bool _syncSignedIn(SharedPreferences preferences) =>
    preferences.getBool(_signedInKey) == true;

/// The onboarding server step, keeping its draft under `sync.connect.` so
/// onboarding's own state is never touched.
const syncServerStepHost = ServerStepHost(
  prefix: _prefix,
  finishSignIn: _finishSyncSignIn,
  signedIn: _syncSignedIn,
  stepLabel: false,
  intro: _connectIntro,
  iosHeader: _connectHeader,
);

/// iOS: the address step's card, with this device looking for the server.
Widget _connectHeader(BuildContext context, String title, String? intro) =>
    Consumer(
      builder: (context, ref, _) => ConnectHeroCard(
        stage: ConnectStage(
          kind: ConnectStageKind.find,
          count: ref.watch(syncLibrarySizesProvider).value?.library,
        ),
        title: title,
        body: intro,
      ),
    );

String _connectIntro(BuildContext context) => localText(
  context,
  'Kuchie keeps your library, reading progress and downloads the same as '
      'Suwayomi on your computer or NAS. Type its address, or let Kuchie look '
      'for it on this Wi-Fi.',
  'Kuchie menyamakan library, progres baca, dan unduhan dengan Suwayomi di '
      'komputer atau NAS-mu. Ketik alamatnya, atau biarkan Kuchie mencarinya '
      'di Wi-Fi ini.',
);

enum _Step { server, analysis, progress }

/// Connecting Suwayomi (design 3.3): address, sign-in, then an analysis that
/// writes nothing and ends in a report. The final button saves what the
/// first sync will do; the engine (PR 8) carries it out.
class SuwayomiConnectFlow extends ConsumerStatefulWidget {
  const SuwayomiConnectFlow({super.key, this.skipServerStep = false});

  /// Starts at the analysis, for a server that is already signed in.
  final bool skipServerStep;

  @override
  ConsumerState<SuwayomiConnectFlow> createState() =>
      _SuwayomiConnectFlowState();
}

class _SuwayomiConnectFlowState extends ConsumerState<SuwayomiConnectFlow> {
  late _Step _step = widget.skipServerStep ? _Step.analysis : _Step.server;
  int _nextRequest = 0;
  String? _activity;
  ConnectChoice _choice = ConnectChoice.merge;
  ConnectChoice _progress = ConnectChoice.merge;
  ConnectAnalysis? _analysis;

  /// What stays on this iPhone for when the server can't be reached.
  final _keep = {
    for (final kind in KeepOnIphone.values)
      if (kind.byDefault) kind,
  };

  /// Where downloads from the server's screens go; the server by default.
  DownloadsTarget _downloads = DownloadsTarget.server;

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(sharedPreferencesProvider).remove(_signedInKey));
  }

  Future<void> _save(ConnectChoice choice, ConnectAnalysis analysis) async {
    // A disconnect finishing in the background would forget this choice.
    await ref.read(syncDisconnectProvider).settled;
    final store = ref.read(syncStateStoreProvider);
    // The server's screens open when the reader leaves this flow.
    await store.setServerUi(false);
    for (final kind in KeepOnIphone.values) {
      await store.setKeeps(kind, _keep.contains(kind));
    }
    await ref.read(downloadsTargetProvider.notifier).set(_downloads);
    await store.setProgressChoice(
      _progress,
      series: [for (final id in analysis.match.links.values) '$id'],
    );
    await store.setConnectChoice(choice);
    if (!mounted) return;
    setState(() {
      _analysis = analysis;
      _step = _Step.progress;
    });
    // Copies what was chosen in the background; the server library opens
    // at once.
    unawaited(ref.read(serverMirrorProvider).start());
  }

  Future<void> _openServer() async {
    ref.invalidate(extensionSuggestionsProvider);
    await ref.read(syncStateStoreProvider).setServerUi(true);
    if (!mounted) return;
    final navigator = Navigator.of(context);
    final router = GoRouter.maybeOf(context);
    // The app moves to the server's screens. Sync and this flow sit above
    // the tabs as plain routes, so they don't close with the switch: close
    // them, then show the server's library. Before, the button did nothing
    // while the server answered.
    final mode = ref.read(serverModeProvider.notifier);
    // It went silent during the copy: what came in shows until it answers.
    final silent =
        ref.read(syncControllerProvider).status is SyncWaitingForServer;
    if (silent) mode.setAway(true);
    mode.refresh();
    unawaited(
      silent
          ? ref.read(syncSchedulerProvider).goOn()
          : ref.read(serverAwayWatcherProvider).check(),
    );
    navigator.popUntil((route) => route.settings is Page || route.isFirst);
    router?.go(const LibraryRoute(categoryId: 0).location);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: detailNavigationAppBar(
      context,
      title: Text(localText(context, 'Connect Suwayomi', 'Hubungkan Suwayomi')),
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: settingsPageConstraints(context),
        child: Column(
          children: [
            Padding(
              padding: settingsUseIOSGroups(context)
                  ? EdgeInsets.fromLTRB(16, 4, 16, 0).onDesktopPageLine(context)
                  : EdgeInsets.fromLTRB(
                      16,
                      16,
                      16,
                      0,
                    ).onDesktopPageLine(context),
              child: _ConnectSteps(
                current: _checking(context)
                    ? _Step.analysis.index
                    : _step.index,
              ),
            ),
            Expanded(
              child: ListTopFade(
                child: switch (_step) {
                  _Step.server => _serverStep(context),
                  _Step.analysis => _AnalysisStep(
                    choice: _choice,
                    progress: _progress,
                    onProgress: (choice) => setState(() => _progress = choice),
                    keep: _keep,
                    onKeep: (kind, keep) => setState(
                      () => keep ? _keep.add(kind) : _keep.remove(kind),
                    ),
                    downloads: _downloads,
                    onDownloads: (target) =>
                        setState(() => _downloads = target),
                    onChoice: (choice) => setState(() => _choice = choice),
                    onSave: _save,
                    onSignInAgain: () => setState(() => _step = _Step.server),
                  ),
                  _Step.progress => ConnectProgress(
                    analysis: _analysis!,
                    onOpen: () => unawaited(_openServer()),
                  ),
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );

  /// The address is being checked or signed in to: the next step's page
  /// shows, with the address step kept underneath so that an error or a
  /// sign-in brings it back as it was.
  bool _checking(BuildContext context) =>
      _step == _Step.server &&
      _activity != null &&
      _activity != context.l10n.onboardingSearching;

  Widget _serverStep(BuildContext context) {
    final checking = _checking(context);
    return Stack(
      children: [
        Offstage(offstage: checking, child: _addressStep(context)),
        if (checking) const _ConnectChecking(answered: false),
      ],
    );
  }

  Widget _addressStep(BuildContext context) {
    final step = ServerStep(
      host: syncServerStepHost,
      nextRequest: _nextRequest,
      onActivityChanged: (activity) {
        if (!mounted) return;
        setState(() => _activity = activity);
        // The keyboard leaves with the address field.
        if (_checking(context)) FocusManager.instance.primaryFocus?.unfocus();
      },
      onSignedIn: () {
        if (!mounted) return;
        ref.invalidate(connectAnalysisProvider);
        setState(() {
          _activity = null;
          _step = _Step.analysis;
        });
      },
    );
    if (settingsUseIOSGroups(context)) {
      return ConnectIOSPage(
        action: (
          label: _activity ?? localText(context, 'Continue', 'Lanjut'),
          onPressed: _activity == null
              ? () => setState(() => _nextRequest++)
              : null,
        ),
        children: [step],
      );
    }
    return _materialServerStep(context, step);
  }

  Widget _materialServerStep(BuildContext context, Widget step) => _StepPage(
    children: [
      step,
      const SizedBox(height: 16),
      FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        onPressed: _activity == null
            ? () => setState(() => _nextRequest++)
            : null,
        child: Text(_activity ?? localText(context, 'Continue', 'Lanjut')),
      ),
    ],
  );
}

/// One stage of connecting: what there is to read scrolls, and the way on
/// stays in the same place at the bottom.
class _StepPage extends StatelessWidget {
  const _StepPage({required this.children, this.action});

  final List<Widget> children;
  final ({String label, VoidCallback? onPressed})? action;

  @override
  Widget build(BuildContext context) => settingsUseIOSGroups(context)
      // iOS: edge-to-edge groups, and the button under them as designed.
      ? ConnectIOSPage(action: action, children: children)
      : SafeArea(
          top: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    0,
                    16,
                    24,
                  ).onDesktopPageLine(context),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children,
                  ),
                ),
              ),
              if (action case (:final label, :final onPressed))
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    8,
                    16,
                    12,
                  ).onDesktopPageLine(context),
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    onPressed: onPressed,
                    child: Text(label),
                  ),
                ),
            ],
          ),
        );
}

/// What a stage is about, in the style of the address stage's title.
class _StepTitle extends StatelessWidget {
  const _StepTitle({required this.title, this.body});

  final String title;
  final String? body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        Text(
          title,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        if (body case final body?) ...[
          const SizedBox(height: 6),
          Text(
            body,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: 20),
      ],
    );
    return settingsUseIOSGroups(context)
        ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: column,
          )
        : column;
  }
}

/// A question on the page: its title, what it means, then the answers.
class _Section extends StatelessWidget {
  const _Section({required this.child, this.title, this.note, this.grouped});

  final String? title;
  final String? note;
  final Widget child;

  /// iOS Settings' heading, group and footer; null follows the platform.
  final bool? grouped;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (grouped ?? settingsUseIOSGroups(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title case final title?)
            SettingsGroupHeading(label: title)
          else
            const ConnectGroupGap(),
          child,
          if (note case final note?) SettingsGroupFooter(note),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title case final title?) ...[
          Text(title, style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
        ],
        if (note case final note?) ...[
          Text(
            note,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
        ],
        child,
      ],
    );
  }
}

/// Answers to pick one from. Their text lines up with the rows that have an
/// icon.
class _Choices<T extends Object> extends StatelessWidget {
  const _Choices({
    required this.value,
    required this.onChanged,
    required this.options,
    this.grouped,
  });

  final T value;
  final ValueChanged<T> onChanged;
  final List<({T value, String title, String note})> options;

  /// iOS Settings' check list; null follows the platform.
  final bool? grouped;

  @override
  Widget build(BuildContext context) =>
      (grouped ?? settingsUseIOSGroups(context))
      ? SettingsGroupCard(
          children: [
            for (final option in options)
              SettingsCheckRow(
                title: option.title,
                subtitle: option.note,
                selected: option.value == value,
                onTap: () => onChanged(option.value),
              ),
          ],
        )
      : ListTileTheme.merge(
          horizontalTitleGap: 8,
          child: RadioGroup<T>(
            groupValue: value,
            onChanged: (value) {
              if (value != null) onChanged(value);
            },
            child: SettingsGroupCard(
              inset: 0,
              children: [
                for (final option in options)
                  RadioListTile<T>(
                    contentPadding: const EdgeInsetsDirectional.only(
                      start: 8,
                      end: 16,
                    ),
                    value: option.value,
                    title: Text(option.title),
                    subtitle: Text(option.note),
                  ),
              ],
            ),
          ),
        );
}

class _AnalysisStep extends ConsumerWidget {
  const _AnalysisStep({
    required this.choice,
    required this.progress,
    required this.onProgress,
    required this.keep,
    required this.onKeep,
    required this.downloads,
    required this.onDownloads,
    required this.onChoice,
    required this.onSave,
    required this.onSignInAgain,
  });

  final ConnectChoice choice;
  final ConnectChoice progress;
  final ValueChanged<ConnectChoice> onProgress;
  final Set<KeepOnIphone> keep;
  final void Function(KeepOnIphone kind, bool keep) onKeep;
  final DownloadsTarget downloads;
  final ValueChanged<DownloadsTarget> onDownloads;
  final ValueChanged<ConnectChoice> onChoice;
  final void Function(ConnectChoice choice, ConnectAnalysis analysis) onSave;
  final VoidCallback onSignInAgain;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final analysis = ref.watch(connectAnalysisProvider);
    return analysis.when(
      loading: () => const _ConnectChecking(answered: true),
      error: (error, _) {
        final signIn = error is ConnectFailure && error.signInNeeded;
        if (error is ConnectFailure && error.anotherServer) {
          return const _AnotherServer();
        }
        return _StepPage(
          action: (
            label: signIn
                ? localText(context, 'Sign in again', 'Masuk lagi')
                : localText(context, 'Try again', 'Coba lagi'),
            onPressed: signIn
                ? onSignInAgain
                : () => ref.invalidate(connectAnalysisProvider),
          ),
          children: [
            _StepTitle(
              title: signIn
                  ? localText(
                      context,
                      'The server asked to sign in again.',
                      'Server meminta masuk lagi.',
                    )
                  : error is ConnectFailure &&
                        error.reachability is SuwayomiUnreachable
                  ? localText(
                      context,
                      "The server can't be reached.",
                      'Server tidak terjangkau.',
                    )
                  : localText(
                      context,
                      "The server's library couldn't be read.",
                      'Library server tidak bisa dibaca.',
                    ),
            ),
          ],
        );
      },
      data: (analysis) => ConnectReport(
        analysis: analysis,
        choice: choice,
        progress: progress,
        onProgress: onProgress,
        keep: keep,
        onKeep: onKeep,
        downloads: downloads,
        onDownloads: onDownloads,
        onChoice: onChoice,
        onSave: (choice) => onSave(choice, analysis),
      ),
    );
  }
}

/// Looking at the server: first its answer to the address, then the two
/// libraries side by side. The address step shows it while it checks, so
/// the way on is at once this page, not a spinner on the button.
class _ConnectChecking extends StatelessWidget {
  const _ConnectChecking({required this.answered});

  /// The server answered the address; the libraries are being compared.
  final bool answered;

  @override
  Widget build(BuildContext context) {
    final title = localText(
      context,
      'Looking at your server',
      'Melihat server-mu',
    );
    final steps = [
      SyncStepView(
        state: answered ? SyncStepState.done : SyncStepState.running,
        title: localText(context, 'Server answered', 'Server menjawab'),
      ),
      SyncStepView(
        state: answered ? SyncStepState.running : SyncStepState.waiting,
        title: localText(
          context,
          'Comparing libraries',
          'Membandingkan library',
        ),
        detail: localText(
          context,
          'This iPhone and the server. Nothing changes yet.',
          'iPhone dan server. Belum ada yang diubah.',
        ),
      ),
    ];
    if (settingsUseIOSGroups(context)) {
      return ConnectIOSPage(
        children: [
          ConnectHeroCard(
            stage: const ConnectStage(kind: ConnectStageKind.compare),
            title: title,
          ),
          const ConnectGroupGap(),
          ConnectStepRows(steps: steps),
        ],
      );
    }
    return _StepPage(
      children: [
        const SizedBox(height: 16),
        _ConnectHero(
          working: true,
          stage: ConnectStageKind.compare,
          title: title,
        ),
        const SizedBox(height: 16),
        SyncStepList(steps: steps),
      ],
    );
  }
}

/// A different server answers than the one still connected, such as a
/// reinstalled one at the same address. It is never merged into silently.
class _AnotherServer extends ConsumerStatefulWidget {
  const _AnotherServer();

  @override
  ConsumerState<_AnotherServer> createState() => _AnotherServerState();
}

class _AnotherServerState extends ConsumerState<_AnotherServer> {
  bool _working = false;

  Future<void> _switch() async {
    setState(() => _working = true);
    try {
      await ref.read(syncDisconnectProvider).disconnect();
    } finally {
      if (mounted) {
        setState(() => _working = false);
        ref.invalidate(connectAnalysisProvider);
      }
    }
  }

  @override
  Widget build(BuildContext context) => _StepPage(
    action: (
      label: localText(context, 'Use this server', 'Pakai server ini'),
      onPressed: _working ? null : _switch,
    ),
    children: [
      _StepTitle(
        title: localText(
          context,
          'This is a different server',
          'Ini server yang berbeda',
        ),
        body: localText(
          context,
          "It isn't the one you connected before. To use it, Kuchie "
              'disconnects the old one first. Your library stays on this '
              'iPhone.',
          'Server ini bukan yang dulu kamu hubungkan. Untuk memakainya, '
              'Kuchie memutus server lama dulu. Library tetap di iPhone ini.',
        ),
      ),
    ],
  );
}

/// The analysis numbers and, for libraries that differ, the three choices.
class ConnectReport extends StatelessWidget {
  const ConnectReport({
    super.key,
    required this.analysis,
    required this.choice,
    required this.onChoice,
    required this.onSave,
    this.keep = const {},
    this.onKeep,
    this.downloads = DownloadsTarget.server,
    this.onDownloads,
    this.progress = ConnectChoice.merge,
    this.onProgress,
  });

  final ConnectAnalysis analysis;
  final ConnectChoice choice;

  /// Whose reading progress stays; null [onProgress] hides the choice.
  final ConnectChoice progress;
  final ValueChanged<ConnectChoice>? onProgress;

  /// What stays on this iPhone; null [onKeep] hides the choice.
  final Set<KeepOnIphone> keep;
  final void Function(KeepOnIphone kind, bool keep)? onKeep;

  /// Where downloads go; null [onDownloads] hides the choice.
  final DownloadsTarget downloads;
  final ValueChanged<DownloadsTarget>? onDownloads;
  final ValueChanged<ConnectChoice> onChoice;
  final ValueChanged<ConnectChoice> onSave;

  @override
  Widget build(BuildContext context) {
    final a = analysis;
    String series(int count) =>
        localText(context, '$count series', '$count series');
    final (title, body) = switch (a.branch) {
      ConnectBranch.localEmpty => (
        localText(context, 'Copy the server library', 'Salin library server'),
        localText(
          context,
          'This iPhone has no series yet, so the first sync copies '
              '${series(a.remoteCount)} from the server.',
          'iPhone ini belum punya series, jadi sync pertama menyalin '
              '${series(a.remoteCount)} dari server.',
        ),
      ),
      ConnectBranch.remoteEmpty => (
        localText(context, 'The server is empty', 'Server masih kosong'),
        localText(
          context,
          'Choose what happens with the ${series(a.localCount)} on this '
              'iPhone. Nothing is deleted.',
          'Pilih apa yang terjadi dengan ${series(a.localCount)} di iPhone '
              'ini. Tidak ada yang dihapus.',
        ),
      ),
      ConnectBranch.allMatched => (
        localText(context, 'Already the same', 'Sudah sama'),
        localText(
          context,
          'Both libraries have the same ${series(a.matched)}. Sync keeps '
              'them that way.',
          'Kedua library punya ${series(a.matched)} yang sama. Sync '
              'menjaganya tetap sama.',
        ),
      ),
      ConnectBranch.differs => (
        localText(context, 'The libraries differ', 'Library berbeda'),
        localText(
          context,
          'Choose how the first sync puts them together.',
          'Pilih cara sync pertama menyatukannya.',
        ),
      ),
    };
    final implied = a.impliedChoice;
    final keepsLibrary = onKeep == null || keep.contains(KeepOnIphone.library);
    final asksToSend = a.branch == ConnectBranch.remoteEmpty;
    // Only series on both sides can have two different progresses.
    final asksProgress = keepsLibrary && a.matched > 0;
    final ios = settingsUseIOSGroups(context);
    return _StepPage(
      action: (
        label: localText(context, 'Start sync', 'Mulai sinkronisasi'),
        onPressed: () async {
          if (keepsLibrary &&
              !await _confirmLoss(
                context,
                implied ?? choice,
                asksProgress ? progress : ConnectChoice.merge,
                a,
              )) {
            return;
          }
          onSave(implied ?? choice);
        },
      ),
      children: [
        if (ios) ...[
          // How the libraries differ at a glance, as in the design.
          ConnectHeroCard(
            stage: ConnectBars(
              onlyHere: a.onlyLocal,
              both: a.matched,
              onlyServer: a.onlyRemote,
            ),
            title: title,
            body: body,
          ),
          if (_Numbers.hasRows(a)) ...[
            const ConnectGroupGap(),
            _Numbers(analysis: a),
          ],
        ] else ...[
          _StepTitle(title: title, body: body),
          _Numbers(analysis: a),
        ],
        // Kept apart, the two libraries are never put together.
        if (implied == null && keepsLibrary) ...[
          if (ios) const ConnectGroupGap() else const SizedBox(height: 12),
          _Choices<ConnectChoice>(
            value: choice,
            onChanged: onChoice,
            options: [
              for (final option in ConnectChoice.values)
                (
                  value: option,
                  title: _choiceTitle(context, option),
                  note: _choiceNote(context, option, a),
                ),
            ],
          ),
        ],
        if (onProgress case final onProgress? when asksProgress) ...[
          if (!ios) const SizedBox(height: 28),
          _ProgressChoice(
            series: a.matched,
            value: progress,
            onChanged: onProgress,
          ),
        ],
        if (onKeep case final onKeep?) ...[
          if (asksToSend) ...[
            if (ios) const ConnectGroupGap() else const SizedBox(height: 12),
            _EmptyServerChoice(
              analysis: a,
              send: keepsLibrary,
              onSend: (send) => onKeep(KeepOnIphone.library, send),
            ),
          ],
          if (!ios) const SizedBox(height: 28),
          _KeepOnIphone(
            analysis: a,
            keep: keep,
            onKeep: onKeep,
            // Chosen above.
            kinds: [
              for (final kind in KeepOnIphone.values)
                if (!asksToSend || kind != KeepOnIphone.library) kind,
            ],
          ),
        ],
        if (onDownloads case final onDownloads?) ...[
          if (!ios) const SizedBox(height: 28),
          DownloadsTargetChoice(
            value: downloads,
            onChanged: onDownloads,
            grouped: true,
          ),
        ],
      ],
    );
  }
}

/// Asks before a first sync that takes series out of a library or replaces
/// reading progress.
Future<bool> _confirmLoss(
  BuildContext context,
  ConnectChoice choice,
  ConnectChoice progress,
  ConnectAnalysis a,
) async {
  final replaced = switch (progress) {
    ConnectChoice.merge => null,
    ConnectChoice.useServer => localText(
      context,
      'For series on both, the reading progress on this iPhone is replaced.',
      'Untuk series yang ada di keduanya, progres baca di iPhone ini diganti.',
    ),
    ConnectChoice.useLocal => localText(
      context,
      'For series on both, the reading progress on the server is replaced.',
      'Untuk series yang ada di keduanya, progres baca di server diganti.',
    ),
  };
  final (count, title, body) = switch (choice) {
    ConnectChoice.merge => (0, '', ''),
    ConnectChoice.useServer => (
      a.replaceable,
      localText(
        context,
        'Remove ${a.replaceable} series from the iPhone library?',
        'Hapus ${a.replaceable} series dari library iPhone?',
      ),
      localText(
        context,
        'They are not on the server. Downloads stay.',
        'Series ini tidak ada di server. Unduhan tetap ada.',
      ),
    ),
    ConnectChoice.useLocal => (
      a.onlyRemote,
      localText(
        context,
        'Remove ${a.onlyRemote} series from the server library?',
        'Hapus ${a.onlyRemote} series dari library server?',
      ),
      localText(
        context,
        'They are not on this iPhone.',
        'Series ini tidak ada di iPhone.',
      ),
    ),
  };
  if (count == 0 && replaced == null) return true;
  return await showAppDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(
            count > 0
                ? title
                : localText(
                    context,
                    'Replace reading progress?',
                    'Ganti progres baca?',
                  ),
          ),
          content: Text([if (count > 0) body, ?replaced].join(' ')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: Text(MaterialLocalizations.of(dialog).cancelButtonLabel),
            ),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(dialog).colorScheme.error,
              ),
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(
                count > 0
                    ? localText(dialog, 'Remove', 'Hapus')
                    : localText(dialog, 'Replace', 'Ganti'),
              ),
            ),
          ],
        ),
      ) ??
      false;
}

/// Whose reading progress the first sync keeps.
class _ProgressChoice extends StatelessWidget {
  const _ProgressChoice({
    required this.series,
    required this.value,
    required this.onChanged,
  });

  final int series;
  final ConnectChoice value;
  final ValueChanged<ConnectChoice> onChanged;

  @override
  Widget build(BuildContext context) => _Section(
    title: localText(context, 'Reading progress', 'Progres baca'),
    note: localText(
      context,
      'For the $series series on both.',
      'Untuk $series series yang ada di keduanya.',
    ),
    child: _Choices<ConnectChoice>(
      value: value,
      onChanged: onChanged,
      options: [
        for (final option in ConnectChoice.values)
          (
            value: option,
            title: switch (option) {
              ConnectChoice.merge => localText(
                context,
                'Merge both',
                'Gabungkan keduanya',
              ),
              ConnectChoice.useServer => localText(
                context,
                'From the server',
                'Dari server',
              ),
              ConnectChoice.useLocal => localText(
                context,
                'From this iPhone',
                'Dari iPhone ini',
              ),
            },
            note: _progressNote(context, option),
          ),
      ],
    ),
  );
}

String _progressNote(
  BuildContext context,
  ConnectChoice choice,
) => switch (choice) {
  ConnectChoice.merge => localText(
    context,
    'Read chapters stay read. The latest page counts.',
    'Chapter yang sudah dibaca tetap terbaca. Halaman terakhir yang dipakai.',
  ),
  ConnectChoice.useServer => localText(
    context,
    'Replaces the reading progress on this iPhone.',
    'Mengganti progres baca di iPhone ini.',
  ),
  ConnectChoice.useLocal => localText(
    context,
    'Replaces the reading progress on the server.',
    'Mengganti progres baca di server.',
  ),
};

/// An empty server: send the iPhone library there, or keep it apart and
/// start with nothing. Apart, it waits here until the server disconnects.
class _EmptyServerChoice extends StatelessWidget {
  const _EmptyServerChoice({
    required this.analysis,
    required this.send,
    required this.onSend,
  });

  final ConnectAnalysis analysis;
  final bool send;
  final ValueChanged<bool> onSend;

  @override
  Widget build(BuildContext context) {
    final a = analysis;
    return _Choices<bool>(
      value: send,
      onChanged: onSend,
      options: [
        (
          value: true,
          title: localText(
            context,
            "Send this iPhone's library",
            'Kirim library iPhone ke server',
          ),
          note: a.unsendable == 0
              ? localText(
                  context,
                  '${a.sendable} series go to the server.',
                  '${a.sendable} series dikirim ke server.',
                )
              : localText(
                  context,
                  '${a.sendable} series go to the server. ${a.unsendable} '
                      'stay only on this iPhone.',
                  '${a.sendable} series dikirim ke server. '
                      '${a.unsendable} tetap hanya di iPhone.',
                ),
        ),
        (
          value: false,
          title: localText(
            context,
            'Start empty on the server',
            'Mulai kosong di server',
          ),
          note: localText(
            context,
            "This iPhone's library stays saved and comes back when you "
                'disconnect.',
            'Library iPhone tetap tersimpan dan kembali saat koneksi '
                'diputus.',
          ),
        ),
      ],
    );
  }
}

String _choiceTitle(BuildContext context, ConnectChoice choice) =>
    switch (choice) {
      ConnectChoice.merge => localText(context, 'Merge', 'Gabungkan'),
      ConnectChoice.useServer => localText(
        context,
        'Use the server library',
        'Pakai data server',
      ),
      ConnectChoice.useLocal => localText(
        context,
        "Use this iPhone's library",
        'Pakai data iPhone',
      ),
    };

String _choiceNote(
  BuildContext context,
  ConnectChoice choice,
  ConnectAnalysis a,
) => switch (choice) {
  ConnectChoice.merge => localText(
    context,
    'Keep every series from both.',
    'Simpan semua series dari keduanya.',
  ),
  ConnectChoice.useServer when a.replaceable == 0 => localText(
    context,
    'Nothing leaves the iPhone library.',
    'Tidak ada yang dihapus dari library iPhone.',
  ),
  ConnectChoice.useServer => localText(
    context,
    '${a.replaceable} series leave the iPhone library. Downloads stay.',
    '${a.replaceable} series dihapus dari library iPhone. Unduhan tetap ada.',
  ),
  ConnectChoice.useLocal when a.onlyRemote == 0 => localText(
    context,
    'Nothing leaves the server library.',
    'Tidak ada yang dihapus dari library server.',
  ),
  ConnectChoice.useLocal => localText(
    context,
    '${a.onlyRemote} series leave the server library.',
    '${a.onlyRemote} series dihapus dari library server.',
  ),
};

/// How many series each side has, then only the differences that exist.
class _Numbers extends StatelessWidget {
  const _Numbers({required this.analysis});

  final ConnectAnalysis analysis;

  /// Whether iOS, which leaves the two totals to the bars, has rows to show.
  static bool hasRows(ConnectAnalysis a) {
    final differ = a.branch == ConnectBranch.differs;
    return (differ && (a.matched > 0 || a.onlyLocal > 0 || a.onlyRemote > 0)) ||
        a.unsendable > 0 ||
        a.notReadableHere > 0;
  }

  /// iOS (design): the totals are on the bars above; here only the
  /// differences, each with its count at the row's end.
  Widget _buildIOS(BuildContext context) {
    final a = analysis;
    final scheme = Theme.of(context).colorScheme;
    Widget row(String label, int count, {String? note}) => ListTile(
      title: Text(label),
      subtitle: note == null
          ? null
          : Text(note, style: TextStyle(color: scheme.onSurfaceVariant)),
      trailing: Text(
        '$count',
        style: TextStyle(
          fontSize: 17,
          color: scheme.onSurfaceVariant,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
    final differ = a.branch == ConnectBranch.differs;
    final readable = localText(
      context,
      'Readable only through the server',
      'Hanya bisa dibaca lewat server',
    );
    // The same series: said once, under "Only on the server".
    final readableUnder =
        differ && a.onlyRemote > 0 && a.notReadableHere == a.onlyRemote;
    return SettingsGroupCard(
      children: [
        if (differ && a.matched > 0)
          row(localText(context, 'On both', 'Ada di keduanya'), a.matched),
        if (differ && a.onlyLocal > 0)
          row(
            localText(context, 'Only on iPhone', 'Hanya di iPhone'),
            a.onlyLocal,
          ),
        if (a.unsendable > 0)
          row(
            localText(context, "Can't be sent", 'Tidak bisa dikirim'),
            a.unsendable,
            note: localText(
              context,
              'Imports, the Kuchie repo, or an extension the server lacks.',
              'Import, repo Kuchie, atau extension yang belum ada di server.',
            ),
          ),
        if (differ && a.onlyRemote > 0)
          row(
            localText(context, 'Only on the server', 'Hanya di server'),
            a.onlyRemote,
            note: readableUnder ? readable : null,
          ),
        if (a.notReadableHere > 0 && !readableUnder)
          row(readable, a.notReadableHere),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (settingsUseIOSGroups(context)) return _buildIOS(context);
    final a = analysis;
    final theme = Theme.of(context);
    Widget side(IconData icon, String label, int count) => Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    icon,
                    size: 18,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '$count',
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    Widget row(String label, int count, {String? note}) => ListTile(
      title: Text(label),
      subtitle: note == null ? null : Text(note),
      trailing: Text(
        '$count',
        style: theme.textTheme.titleMedium?.copyWith(
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
    // An empty side makes everything on the other one different.
    final differ = a.branch == ConnectBranch.differs;
    return SettingsGroupCard(
      inset: 0,
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              side(
                FluentIcons.phone_24_regular,
                kuchieDeviceName,
                a.localCount,
              ),
              const VerticalDivider(width: 1),
              side(FluentIcons.server_24_regular, 'Server', a.remoteCount),
            ],
          ),
        ),
        if (differ && a.matched > 0)
          row(localText(context, 'On both', 'Ada di keduanya'), a.matched),
        if (differ && a.onlyLocal > 0)
          row(
            localText(context, 'Only on iPhone', 'Hanya di iPhone'),
            a.onlyLocal,
          ),
        if (a.unsendable > 0)
          row(
            localText(context, "Can't be sent", 'Tidak bisa dikirim'),
            a.unsendable,
            note: localText(
              context,
              'Imports, the Kuchie repo, or an extension the server lacks.',
              'Import, repo Kuchie, atau extension yang belum ada di server.',
            ),
          ),
        if (differ && a.onlyRemote > 0)
          row(
            localText(context, 'Only on the server', 'Hanya di server'),
            a.onlyRemote,
          ),
        if (a.notReadableHere > 0)
          row(
            localText(
              context,
              'Readable only through the server',
              'Hanya bisa dibaca lewat server',
            ),
            a.notReadableHere,
          ),
      ],
    );
  }
}

/// What stays on this iPhone while connected, for when the server can't
/// be reached or is disconnected.
class _KeepOnIphone extends StatelessWidget {
  const _KeepOnIphone({
    required this.analysis,
    required this.keep,
    required this.onKeep,
    this.kinds = KeepOnIphone.values,
  });

  final ConnectAnalysis analysis;
  final Set<KeepOnIphone> keep;
  final void Function(KeepOnIphone kind, bool keep) onKeep;

  /// The ones to ask about.
  final List<KeepOnIphone> kinds;

  @override
  Widget build(BuildContext context) {
    final extensions = analysis.toInstall.length;
    (String, String) copy(KeepOnIphone kind) => switch (kind) {
      KeepOnIphone.stores => (
        localText(context, 'Extension stores', 'Store extension'),
        localText(
          context,
          "The server's stores, to install extensions here.",
          'Store milik server, untuk memasang extension di iPhone.',
        ),
      ),
      KeepOnIphone.extensions => (
        localText(context, 'Extensions', 'Extension'),
        extensions == 0
            ? localText(
                context,
                'Read from the source without the server.',
                'Membaca langsung dari source tanpa server.',
              )
            : localText(
                context,
                '$extensions to install, in the background. Read from the source without the server.',
                '$extensions akan dipasang di latar belakang. Membaca langsung dari source tanpa server.',
              ),
      ),
      KeepOnIphone.library => (
        localText(context, 'Library & history', 'Library & riwayat'),
        localText(
          context,
          'Library, categories, progress, history and bookmarks.',
          'Library, kategori, progres, riwayat, dan bookmark.',
        ),
      ),
    };
    return _Section(
      title: localText(context, 'Keep on this iPhone', 'Simpan di iPhone'),
      note: localText(
        context,
        "While connected you use the server's library. What you keep here stays usable when the server can't be reached or you disconnect.",
        'Selama terhubung, Anda memakai library server. Yang disimpan di sini tetap bisa dipakai saat server tidak terjangkau atau koneksi diputus.',
      ),
      child: SettingsGroupCard(
        inset: settingsUseIOSGroups(context) ? null : 0,
        children: [
          for (final kind in kinds)
            CompactSwitchListTile(
              value: keep.contains(kind),
              onChanged: (value) => onKeep(kind, value),
              title: Text(copy(kind).$1),
              subtitle: Text(copy(kind).$2),
            ),
        ],
      ),
    );
  }
}

/// Where chapters downloaded from the server's screens are kept: on the
/// server, on this iPhone, or both. Shown when connecting and in Sync.
class DownloadsTargetChoice extends StatelessWidget {
  const DownloadsTargetChoice({
    super.key,
    required this.value,
    required this.onChanged,
    this.showTitle = true,
    this.grouped = false,
  });

  final DownloadsTarget value;
  final ValueChanged<DownloadsTarget> onChanged;

  /// Off where the page title already says it.
  final bool showTitle;

  /// On iOS, a heading, a check list and a footer, as connecting shows it.
  final bool grouped;

  @override
  Widget build(BuildContext context) {
    final ios = grouped && settingsUseIOSGroups(context);
    (String, String) copy(DownloadsTarget target) => switch (target) {
      DownloadsTarget.server => (
        localText(context, 'Server', 'Server'),
        localText(
          context,
          'Downloads stay on the server and need it to open.',
          'Unduhan disimpan di server dan butuh server untuk dibuka.',
        ),
      ),
      DownloadsTarget.iphone => (
        localText(context, 'This iPhone', 'iPhone ini'),
        localText(
          context,
          'Saved here only, readable without the server. Uses storage.',
          'Hanya disimpan di iPhone, bisa dibaca tanpa server. Memakai ruang penyimpanan.',
        ),
      ),
      DownloadsTarget.both => (
        localText(context, 'Both', 'Keduanya'),
        localText(
          context,
          "On the server with a copy here, including the server's own downloads. Uses storage.",
          'Di server dengan salinan di iPhone, termasuk unduhan server yang sudah ada. Memakai ruang penyimpanan.',
        ),
      ),
    };
    return _Section(
      grouped: ios,
      title: showTitle
          ? localText(context, 'Downloaded chapters', 'Chapter yang diunduh')
          : null,
      note: showTitle
          ? localText(
              context,
              'Where chapters you download are kept. You can change this later in Sync.',
              'Tempat chapter yang Anda unduh disimpan. Bisa diubah nanti di Sync.',
            )
          : localText(
              context,
              'Where chapters you download from the server\'s screens are kept.',
              'Tempat chapter yang Anda unduh dari layar server disimpan.',
            ),
      child: _Choices<DownloadsTarget>(
        grouped: ios,
        value: value,
        onChanged: onChanged,
        options: [
          for (final target in DownloadsTarget.values)
            (value: target, title: copy(target).$1, note: copy(target).$2),
        ],
      ),
    );
  }
}

/// Connected: what is ready and what is still being copied here, one row
/// per step. The server library opens at once; copying goes on behind it.
class ConnectProgress extends ConsumerWidget {
  const ConnectProgress({
    super.key,
    required this.analysis,
    required this.onOpen,
  });

  final ConnectAnalysis analysis;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final mirror = ref.watch(serverMirrorProvider);
    // What the server holds now: the count read before connecting stays 0
    // for an empty server while this iPhone's library is being sent.
    final sizes = ref.watch(syncLibrarySizesProvider).value;
    final shared = sizes?.server;
    return ValueListenableBuilder<MirrorProgress>(
      valueListenable: mirror.progress,
      builder: (context, progress, _) {
        // Until the first sync ends only part of the library is counted.
        // After it, the server can have fewer series than before.
        final serverSeries =
            shared != null && progress.library == MirrorStep.done
            ? shared
            : math.max(analysis.remoteCount, shared ?? 0);
        SyncStepState state(MirrorStep step) => switch (step) {
          MirrorStep.waiting => SyncStepState.waiting,
          MirrorStep.running => SyncStepState.running,
          MirrorStep.done => SyncStepState.done,
          // It goes on by itself: nothing for the reader to put right.
          MirrorStep.failed => SyncStepState.waiting,
          MirrorStep.off => SyncStepState.skipped,
        };
        final extensionsDetail = switch (progress.extensions) {
          MirrorStep.off => localText(
            context,
            'Not kept on this iPhone',
            'Tidak disimpan di iPhone',
          ),
          MirrorStep.done when progress.extensionsTotal == 0 => localText(
            context,
            'Already the same as the server',
            'Sudah sama dengan server',
          ),
          MirrorStep.done => [
            localText(
              context,
              '${progress.extensionsInstalled} installed',
              '${progress.extensionsInstalled} terpasang',
            ),
            if (progress.extensionsFailed.isNotEmpty)
              localText(
                context,
                'not installed: ${progress.extensionsFailed.join(', ')}',
                'tidak terpasang: ${progress.extensionsFailed.join(', ')}',
              ),
          ].join(' · '),
          MirrorStep.failed => [
            if (progress.extensionsInstalled > 0)
              localText(
                context,
                '${progress.extensionsInstalled} installed',
                '${progress.extensionsInstalled} terpasang',
              ),
            localText(
              context,
              'Will try again on the next sync',
              'Dicoba lagi pada sync berikutnya',
            ),
          ].join(' · '),
          _ when progress.extensionsTotal > 0 => [
            localText(
              context,
              '${progress.extensionsDone} of ${progress.extensionsTotal}',
              '${progress.extensionsDone} dari ${progress.extensionsTotal}',
            ),
            ?progress.extensionName,
          ].join(' · '),
          _ => localText(context, 'Checking stores…', 'Memeriksa store…'),
        };
        final steps = {progress.library, progress.extensions};
        final working =
            steps.contains(MirrorStep.running) ||
            steps.contains(MirrorStep.waiting);
        final ready = !working && !steps.contains(MirrorStep.failed);
        if (settingsUseIOSGroups(context)) {
          return _buildIOS(
            context,
            progress: progress,
            working: working,
            ready: ready,
            serverSeries: serverSeries,
            shared: shared,
            library: sizes?.library,
            state: state,
            extensionsDetail: extensionsDetail,
          );
        }
        return _StepPage(
          action: (
            label: localText(
              context,
              'Open the server library',
              'Buka library server',
            ),
            onPressed: onOpen,
          ),
          children: [
            const SizedBox(height: 16),
            _ConnectHero(
              working: working,
              stage: ready ? ConnectStageKind.done : ConnectStageKind.copy,
              title: ready
                  ? localText(context, 'All set', 'Semua siap')
                  : localText(
                      context,
                      'Setting things up',
                      'Menyiapkan semuanya',
                    ),
            ),
            const SizedBox(height: 16),
            SyncStepList(
              steps: [
                SyncStepView(
                  state: SyncStepState.done,
                  title: localText(context, 'Connected', 'Terhubung'),
                  detail: analysis.serverAddress,
                ),
                SyncStepView(
                  state: SyncStepState.done,
                  title: localText(
                    context,
                    'Server library ready',
                    'Library server siap',
                  ),
                  detail: localText(
                    context,
                    '$serverSeries series',
                    '$serverSeries series',
                  ),
                ),
                SyncStepView(
                  state: state(progress.library),
                  title: localText(
                    context,
                    'Library & history on this iPhone',
                    'Library & riwayat di iPhone',
                  ),
                  detail: switch (progress.library) {
                    MirrorStep.off => localText(
                      context,
                      'Stays as it is, apart from the server',
                      'Tetap seperti semula, terpisah dari server',
                    ),
                    MirrorStep.done => localText(
                      context,
                      '${progress.librarySeries} series on this iPhone',
                      '${progress.librarySeries} series di iPhone ini',
                    ),
                    MirrorStep.failed => localText(
                      context,
                      'Will try again on the next sync',
                      'Dicoba lagi pada sync berikutnya',
                    ),
                    _ => localText(context, 'Copying…', 'Menyalin…'),
                  },
                ),
                SyncStepView(
                  state: state(progress.extensions),
                  title: localText(
                    context,
                    'Extensions on this iPhone',
                    'Extension di iPhone',
                  ),
                  detail: extensionsDetail,
                  progress:
                      progress.extensions == MirrorStep.running &&
                          progress.extensionsTotal > 0
                      ? progress.extensionsDone / progress.extensionsTotal
                      : null,
                ),
              ],
            ),
            if (working) ...[
              const SizedBox(height: 16),
              Text(
                localText(
                  context,
                  'Copying goes on in the background; the server library is ready now.',
                  'Penyalinan berjalan di latar belakang; library server sudah bisa dibuka sekarang.',
                ),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

extension on ConnectProgress {
  /// iOS (design): the stage with what travels, then the steps as a group.
  /// The address is on Sync's page; it isn't repeated here.
  Widget _buildIOS(
    BuildContext context, {
    required MirrorProgress progress,
    required bool working,
    required bool ready,
    required int serverSeries,
    required int? shared,
    required int? library,
    required SyncStepState Function(MirrorStep step) state,
    required String extensionsDetail,
  }) {
    final copying =
        progress.library == MirrorStep.running ||
        progress.library == MirrorStep.waiting;
    final copiedSoFar = math.min(shared ?? 0, serverSeries);
    return _StepPage(
      action: (
        label: localText(
          context,
          'Open the server library',
          'Buka library server',
        ),
        onPressed: onOpen,
      ),
      children: [
        ConnectHeroCard(
          stage: ConnectStage(
            kind: ready ? ConnectStageKind.done : ConnectStageKind.copy,
            count: progress.library == MirrorStep.done
                ? progress.librarySeries
                : library,
            copied: working && copying && serverSeries > 0
                ? (done: copiedSoFar, total: serverSeries)
                : null,
          ),
          title: ready
              ? localText(context, 'All set', 'Semua siap')
              : localText(context, 'Setting things up', 'Menyiapkan semuanya'),
        ),
        const ConnectGroupGap(),
        ConnectStepRows(
          pop: true,
          steps: [
            SyncStepView(
              state: SyncStepState.done,
              title: localText(
                context,
                'Server library ready',
                'Library server siap',
              ),
              detail: localText(
                context,
                '$serverSeries series',
                '$serverSeries series',
              ),
            ),
            SyncStepView(
              state: state(progress.library),
              title: localText(
                context,
                'Library & history on this iPhone',
                'Library & riwayat di iPhone',
              ),
              detail: switch (progress.library) {
                MirrorStep.off => localText(
                  context,
                  'Stays as it is, apart from the server',
                  'Tetap seperti semula, terpisah dari server',
                ),
                MirrorStep.done => localText(
                  context,
                  '${progress.librarySeries} series on this iPhone',
                  '${progress.librarySeries} series di iPhone ini',
                ),
                MirrorStep.failed => localText(
                  context,
                  'Will try again on the next sync',
                  'Dicoba lagi pada sync berikutnya',
                ),
                _ => localText(context, 'Copying…', 'Menyalin…'),
              },
              progress:
                  progress.library == MirrorStep.running && serverSeries > 0
                  ? copiedSoFar / serverSeries
                  : null,
            ),
            SyncStepView(
              state: state(progress.extensions),
              title: localText(
                context,
                'Extensions on this iPhone',
                'Extension di iPhone',
              ),
              // The design counts them in the line, with no bar.
              detail: extensionsDetail,
            ),
          ],
        ),
        if (working)
          SettingsGroupFooter(
            localText(
              context,
              'Copying goes on in the background; the server library is ready now.',
              'Penyalinan berjalan di latar belakang; library server sudah bisa dibuka sekarang.',
            ),
          ),
      ],
    );
  }
}

/// Where the reader is in connecting: the address, what to sync, then the
/// copy. Done stages take the accent colour.
class _ConnectSteps extends StatelessWidget {
  const _ConnectSteps({required this.current});

  final int current;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final labels = [
      localText(context, 'Address', 'Alamat'),
      localText(context, 'What to sync', 'Yang disinkron'),
      localText(context, 'Copy', 'Salin'),
    ];
    if (settingsUseIOSGroups(context)) return _buildIOS(context, labels);
    return Semantics(
      label: localText(
        context,
        'Step ${current + 1} of ${labels.length}: ${labels[current]}',
        'Langkah ${current + 1} dari ${labels.length}: ${labels[current]}',
      ),
      excludeSemantics: true,
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    height: 4,
                    decoration: BoxDecoration(
                      color: i <= current
                          ? scheme.primary
                          : scheme.outlineVariant.withValues(alpha: .5),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    labels[i],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: i == current
                          ? scheme.primary
                          : scheme.onSurfaceVariant,
                      fontWeight: i == current ? FontWeight.w600 : null,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

extension on _ConnectSteps {
  /// iOS (design): the bars of the steps reached are filled, the current one
  /// filling in; their names are bright, done ones with a check.
  Widget _buildIOS(BuildContext context, List<String> labels) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: localText(
        context,
        'Step ${current + 1} of ${labels.length}: ${labels[current]}',
        'Langkah ${current + 1} dari ${labels.length}: ${labels[current]}',
      ),
      excludeSemantics: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < labels.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: ColoredBox(
                      color: scheme.surfaceContainerHighest,
                      child: SizedBox(
                        height: 4,
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TweenAnimationBuilder<double>(
                            // A new key per step: the current bar fills in.
                            key: ValueKey('$i:${i == current}'),
                            tween: Tween(
                              begin: i == current ? 0 : null,
                              end: i <= current ? 1 : 0,
                            ),
                            duration: context.motionDuration(
                              const Duration(milliseconds: 800),
                            ),
                            curve: const Cubic(.2, .8, .2, 1),
                            builder: (context, fill, _) => FractionallySizedBox(
                              widthFactor: fill,
                              heightFactor: 1,
                              child: ColoredBox(color: scheme.primary),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    i < current ? '✓ ${labels[i]}' : labels[i],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: i <= current
                          ? scheme.onSurface
                          : scheme.onSurfaceVariant.withValues(alpha: .7),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The scarf between the iPhone and the server, with what it is doing.
class _ConnectHero extends StatelessWidget {
  const _ConnectHero({
    required this.working,
    required this.title,
    required this.stage,
  });

  final bool working;
  final String title;

  /// On iOS, the small stage drawn instead of the scarf.
  final ConnectStageKind stage;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      if (settingsUseIOSGroups(context)) ...[
        ConnectStage(kind: stage),
        const SizedBox(height: 12),
      ] else ...[
        ScarfLink(working: working),
        const SizedBox(height: 4),
      ],
      Text(
        title,
        textAlign: TextAlign.center,
        style: Theme.of(
          context,
        ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
    ],
  );
}
