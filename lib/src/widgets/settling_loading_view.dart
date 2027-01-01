import 'dart:async';
import 'dart:math' as math;

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../features/local_collection/data/local_collection_platform.dart';
import '../features/local_collection/data/local_library_bridge.dart';
import '../features/local_collection/presentation/local_ui.dart';
import '../features/sync/controller/server_mode.dart';
import '../features/sync/controller/sync_settling.dart';
import '../features/sync/data/suwayomi/suwayomi_reachability.dart'
    show isSyncAuthFailure, isSyncConnectionError;
import '../utils/extensions/custom_extensions.dart';
import '../utils/misc/readable_error.dart';
import 'custom_circular_progress_indicator.dart';
import 'emoticons.dart';
import 'kuchie_face.dart';

/// Asks again while the answer only isn't ready yet: up to twice more, or
/// for as long as a sync runs. [wanted] ends it once nobody waits any more.
Future<T> untilReady<T>(
  Future<T> Function() ask, {
  required bool Function() syncing,
  required bool Function() wanted,
}) async {
  for (var attempt = 0; ; attempt++) {
    try {
      return await ask();
    } catch (error) {
      if (!wanted()) rethrow;
      final busy = syncing();
      if (!isNotReadyYet(error, syncing: busy)) rethrow;
      if (!busy && attempt >= 2) rethrow;
      await Future<void>.delayed(_pause(attempt));
      if (!wanted()) rethrow;
    }
  }
}

Duration _pause(int attempt) =>
    Duration(seconds: math.min(8, 1 << math.min(attempt, 3)));

/// The loading view of something that can take a while. After a few seconds
/// it says why.
class SettlingLoadingView extends ConsumerStatefulWidget {
  const SettlingLoadingView({
    super.key,
    this.waitingFor,
    this.filling = false,
    this.after = _after,
  });

  /// What takes long when no sync is running; null says nothing.
  final String? waitingFor;

  /// A list being filled rather than a page that opens by itself.
  final bool filling;
  final Duration after;

  static const _after = Duration(seconds: 4);

  @override
  ConsumerState<SettlingLoadingView> createState() =>
      _SettlingLoadingViewState();
}

class _SettlingLoadingViewState extends ConsumerState<SettlingLoadingView> {
  late final Timer _timer = Timer(widget.after, () {
    if (mounted) setState(() => _long = true);
  });
  bool _long = false;

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reason = !_long
        ? null
        : widget.filling
        ? localText(context, 'Syncing…', 'Menyinkronkan…')
        : ref.watch(syncSettlingProvider)
        ? localText(
            context,
            'Still syncing with Suwayomi. This opens by itself.',
            'Masih sinkron dengan Suwayomi. Ini terbuka sendiri.',
          )
        : widget.waitingFor;
    const loading = CenterKuchieShimmerIndicator();
    if (reason == null) return loading;
    final text = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Text(
        reason,
        textAlign: TextAlign.center,
        style: context.textTheme.bodyMedium?.copyWith(
          color: context.colorScheme.onSurfaceVariant,
        ),
      ),
    );
    // Hung below the icon, which stays where it was.
    final height = context.height * .35;
    return Center(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          SizedBox(width: double.infinity, height: height, child: loading),
          Positioned(top: height, left: 0, right: 0, child: text),
        ],
      ),
    );
  }
}

enum _Filled { library, history, extensions }

/// [child] tells of an empty list. While the first copy from the server is
/// still filling that list, this loads instead, and says so when the server
/// fell silent before it was done.
class EmptyUnlessFilling extends ConsumerWidget {
  const EmptyUnlessFilling.library({super.key, required this.child})
    : _list = _Filled.library;

  const EmptyUnlessFilling.history({super.key, required this.child})
    : _list = _Filled.history;

  /// Stores, extensions and sources.
  const EmptyUnlessFilling.extensions({super.key, required this.child})
    : _list = _Filled.extensions;

  final Widget child;
  final _Filled _list;

  @override
  Widget build(BuildContext context, WidgetRef ref) => switch (ref.watch(
    switch (_list) {
      _Filled.library => libraryCopyProvider,
      _Filled.history => historyCopyProvider,
      _Filled.extensions => extensionsCopyProvider,
    },
  )) {
    CopyState.whole => child,
    CopyState.filling => const SettlingLoadingView(filling: true),
    CopyState.waiting => Emoticons(
      face: KuchieFace.paused,
      title: localText(context, 'Waiting for the server', 'Menunggu server'),
    ),
  };
}

/// [child] tells of an error. While a sync runs and the error may only mean
/// "not here yet", this loads instead and asks again by itself. So it does
/// while a server that didn't answer, or refused the login, is asked once more:
/// if that stays so, this iPhone's copy takes the page's place.
class ErrorUnlessSyncing extends ConsumerStatefulWidget {
  const ErrorUnlessSyncing({
    super.key,
    required this.error,
    required this.trace,
    required this.onRetry,
    this.loading = const SettlingLoadingView(),
    required this.child,
  });

  final Object error;

  /// New with every failure, also when the error is the same object.
  final StackTrace trace;
  final VoidCallback onRetry;
  final Widget loading;
  final Widget child;

  @override
  ConsumerState<ErrorUnlessSyncing> createState() => _ErrorUnlessSyncingState();
}

class _ErrorUnlessSyncingState extends ConsumerState<ErrorUnlessSyncing> {
  Timer? _timer;
  int _attempt = 0;

  /// The sync ended, or the server answers after all: asked one last time,
  /// whose answer counts.
  bool _last = false;
  bool _waiting = false;
  bool _serverAsked = false;
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    ref.read(syncSettlingProvider) ? _wait() : _askServer();
  }

  void _wait() {
    _waiting = true;
    _timer?.cancel();
    _timer = Timer(_pause(_attempt++), widget.onRetry);
  }

  /// Loads on during the first check only; later ones just tell the app.
  void _askServer() {
    final refused = isSyncAuthFailure(widget.error);
    if (!refused && !isSyncConnectionError(widget.error)) return;
    if (!ref.read(localCopyStandsByProvider)) {
      // This iPhone's copy took over before the server refused this page.
      if (refused && !_serverAsked && ref.read(localLibraryActiveProvider)) {
        _serverAsked = true;
        _awaitCopy();
      }
      return;
    }
    // It failed once more during that first check.
    if (_asking) return;
    final first = _asking = _waiting = !_serverAsked;
    _serverAsked = true;
    unawaited(
      ref.read(serverAwayWatcherProvider).check().then((answers) {
        _asking = false;
        if (!first || !mounted || !_waiting) return;
        if (answers) return _askLast();
        if (ref.read(localCopyStandsByProvider)) {
          return setState(() => _waiting = false);
        }
        _awaitCopy();
      }),
    );
  }

  /// This iPhone's copy takes the page's place once it is read, which ends
  /// this. The timer is only for a copy that never comes.
  void _awaitCopy() {
    _waiting = true;
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 10), () {
      if (mounted) setState(() => _waiting = false);
    });
  }

  @override
  void didUpdateWidget(ErrorUnlessSyncing old) {
    super.didUpdateWidget(old);
    if (identical(old.error, widget.error) &&
        identical(old.trace, widget.trace)) {
      return;
    }
    if (_last) {
      _timer?.cancel();
      _waiting = _last = false;
      _askServer();
    } else if (ref.read(syncSettlingProvider)) {
      _wait();
    } else {
      _askServer();
    }
  }

  void _askLast() {
    _last = true;
    _timer?.cancel();
    // Nothing answers: show what went wrong after all.
    _timer = Timer(const Duration(seconds: 30), () {
      if (mounted) setState(() => _waiting = _last = false);
    });
    widget.onRetry();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(syncSettlingProvider, (was, settling) {
      if (settling) {
        if (!_waiting) setState(_wait);
      } else if ((was ?? false) && _waiting) {
        _askLast();
      }
    });
    return _waiting ? widget.loading : widget.child;
  }
}
