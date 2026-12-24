import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/sync/controller/connect_analysis.dart';
import 'package:kuchie/src/features/sync/controller/extension_sync.dart';
import 'package:kuchie/src/features/sync/controller/server_mirror.dart';
import 'package:kuchie/src/features/sync/controller/server_mode.dart';
import 'package:kuchie/src/features/sync/controller/sync_controller.dart';
import 'package:kuchie/src/features/sync/controller/sync_engine.dart';
import 'package:kuchie/src/features/sync/controller/sync_engine_provider.dart';
import 'package:kuchie/src/features/sync/controller/sync_library_sizes.dart';
import 'package:kuchie/src/features/sync/controller/sync_scheduler.dart';
import 'package:kuchie/src/features/sync/data/suwayomi/suwayomi_identity.dart';
import 'package:kuchie/src/features/sync/data/suwayomi/suwayomi_library_reader.dart';
import 'package:kuchie/src/features/sync/data/sync_state_store.dart';
import 'package:kuchie/src/features/sync/domain/sync_status.dart';
import 'package:kuchie/src/features/sync/presentation/suwayomi_connect_flow.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Records first syncs instead of running them.
class _RecordingEngine extends SyncEngine {
  _RecordingEngine(SyncStateStore store)
    : super(
        catalog: () => throw UnimplementedError(),
        store: store,
        probe: () => throw UnimplementedError(),
        backendAt: (_) => throw UnimplementedError(),
        localSources: () => throw UnimplementedError(),
        ensureServerIdentity: (_) => throw UnimplementedError(),
      );

  final runs = <bool>[];

  @override
  Future<void> prepare() async {}

  @override
  Future<SyncReport> sync({bool manual = false}) async {
    runs.add(manual);
    return const SyncReport(SyncOutcome.skipped);
  }
}

/// Records that copying to this iPhone started, instead of copying.
class _FakeMirror extends Fake implements ServerMirror {
  var started = 0;

  @override
  final progress = ValueNotifier(const MirrorProgress());

  @override
  Future<void> start() async => started++;
}

class _Watcher extends Fake implements ServerAwayWatcher {
  _Watcher({this.answers = true});

  final bool answers;
  var checks = 0;

  @override
  Future<bool> check() async {
    checks++;
    return answers;
  }
}

LocalSeriesRef _local(String id, {String? source = 'p:1'}) => LocalSeriesRef(
  id: id,
  title: id,
  sourceId: source,
  locator: source == null ? null : '/$id',
);

RemoteSeriesRef _remote(int id, String url, {String source = '1'}) =>
    RemoteSeriesRef(id: id, title: url, sourceId: source, url: '/$url');

ConnectAnalysis _analyze(
  List<LocalSeriesRef> local,
  List<RemoteSeriesRef> remote,
) => analyzeConnection(
  serverAddress: 'http://server',
  local: local,
  server: ServerLibrary(series: remote, packages: {'p'}),
  localSourceIds: {'1'},
);

void main() {
  test('an empty iPhone copies the server', () {
    final a = _analyze([], [_remote(1, 'a'), _remote(2, 'b')]);
    expect(a.branch, ConnectBranch.localEmpty);
    expect(a.impliedChoice, ConnectChoice.useServer);
    expect((a.localCount, a.remoteCount, a.onlyRemote), (0, 2, 2));
  });

  test('an empty server gets this iPhone, except what it cannot read', () {
    final a = _analyze([
      _local('a'),
      _local('b'),
      _local('cbz', source: null),
    ], []);
    expect(a.branch, ConnectBranch.remoteEmpty);
    expect(a.impliedChoice, ConnectChoice.useLocal);
    expect((a.sendable, a.unsendable), (2, 1));
  });

  test('series kept from a server match it again, under any number', () {
    LocalSeriesRef kept(int id, String url) => LocalSeriesRef(
      id: serverOnlySeriesId('$id'),
      title: url,
      sourceId: serverOnlySourceId,
      mangaId: '$id',
      locator: serverOnlyLocator('9', '/$url'),
    );
    final a = _analyze(
      [kept(1, 'a'), kept(2, 'b')],
      [_remote(2, 'a', source: '9')],
    );
    expect((a.matched, a.onlyLocal, a.onlyRemote), (1, 1, 0));
    expect((a.sendable, a.replaceable), (0, 0));
  });

  test('matching libraries just sync', () {
    final a = _analyze(
      [_local('a'), _local('b')],
      [_remote(1, 'a'), _remote(2, 'b')],
    );
    expect(a.branch, ConnectBranch.allMatched);
    expect(a.impliedChoice, ConnectChoice.merge);
    expect(a.matched, 2);
  });

  test('different libraries ask, with every number of the report', () {
    final a = _analyze(
      [_local('a'), _local('b'), _local('cbz', source: null)],
      [_remote(1, 'a'), _remote(2, 'c'), _remote(3, 'd', source: '9')],
    );
    expect(a.branch, ConnectBranch.differs);
    expect(a.impliedChoice, isNull);
    expect((a.localCount, a.remoteCount, a.matched), (3, 3, 1));
    expect((a.onlyLocal, a.sendable, a.unsendable), (2, 1, 1));
    expect((a.onlyRemote, a.readableHere, a.notReadableHere), (2, 1, 1));
  });

  test(
    'the choice is saved for the engine and forgotten on disconnect',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = SyncStateStore(await SharedPreferences.getInstance());
      expect(store.connectChoice, isNull);
      await store.setConnectChoice(ConnectChoice.useServer);
      expect(store.connectChoice, ConnectChoice.useServer);
      await store.forgetServer();
      expect(store.connectChoice, isNull);
    },
  );

  group('report', () {
    Future<List<ConnectChoice>> pump(
      WidgetTester tester,
      ConnectAnalysis a,
    ) async {
      final saved = <ConnectChoice>[];
      var choice = ConnectChoice.merge;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => ConnectReport(
                analysis: a,
                choice: choice,
                onChoice: (value) => setState(() => choice = value),
                onSave: saved.add,
              ),
            ),
          ),
        ),
      );
      return saved;
    }

    testWidgets('libraries that differ offer three choices', (tester) async {
      final saved = await pump(
        tester,
        _analyze(
          [_local('a'), _local('b')],
          [_remote(1, 'a'), _remote(2, 'c')],
        ),
      );
      expect(find.text('The libraries differ'), findsOneWidget);
      expect(
        find.text('1 series leave the iPhone library. Downloads stay.'),
        findsOneWidget,
      );
      expect(find.text('1 series leave the server library.'), findsOneWidget);
      await tester.tap(find.text('Use the server library'));
      await tester.pump();
      await tester.ensureVisible(find.text('Start sync'));
      await tester.tap(find.text('Start sync'));
      await tester.pumpAndSettle();
      // Series leave a library: it asks, and Cancel changes nothing.
      expect(
        find.text('Remove 1 series from the iPhone library?'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(saved, isEmpty);
      await tester.tap(find.text('Start sync'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(saved, [ConnectChoice.useServer]);
    });

    testWidgets('a choice that removes nothing says so', (tester) async {
      await pump(
        tester,
        _analyze([_local('a')], [_remote(1, 'a'), _remote(2, 'c')]),
      );
      expect(find.text('Nothing leaves the iPhone library.'), findsOneWidget);
    });

    testWidgets('replacing reading progress is a choice, and asks first', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final saved = <ConnectChoice>[];
      var progress = ConnectChoice.merge;
      Future<void> pumpReport(ConnectAnalysis analysis) => tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => ConnectReport(
                analysis: analysis,
                choice: ConnectChoice.merge,
                onChoice: (_) {},
                onSave: saved.add,
                progress: progress,
                onProgress: (value) => setState(() => progress = value),
              ),
            ),
          ),
        ),
      );
      // Nothing on both sides: no progress to choose.
      await pumpReport(_analyze([_local('a')], [_remote(1, 'b')]));
      expect(find.text('Reading progress'), findsNothing);

      // Asked even when the libraries are the same.
      await pumpReport(_analyze([_local('a')], [_remote(1, 'a')]));
      expect(find.text('For the 1 series on both.'), findsOneWidget);
      await tester.tap(find.text('From this iPhone'));
      await tester.pump();
      await tester.tap(find.text('Start sync'));
      await tester.pumpAndSettle();
      expect(find.text('Replace reading progress?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(saved, isEmpty);
      await tester.tap(find.text('Merge both'));
      await tester.pump();
      await tester.tap(find.text('Start sync'));
      await tester.pumpAndSettle();
      expect(saved, [ConnectChoice.merge]);
    });

    testWidgets('merging removes nothing, so it does not ask', (tester) async {
      final saved = await pump(
        tester,
        _analyze([_local('a')], [_remote(1, 'c')]),
      );
      await tester.ensureVisible(find.text('Start sync'));
      await tester.tap(find.text('Start sync'));
      await tester.pumpAndSettle();
      expect(saved, [ConnectChoice.merge]);
    });

    testWidgets('an empty server asks whether to send or start empty', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 2000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final keep = {...KeepOnIphone.values};
      final saved = <ConnectChoice>[];
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => ConnectReport(
                analysis: _analyze([
                  _local('a'),
                  _local('cbz', source: null),
                ], []),
                choice: ConnectChoice.merge,
                keep: keep,
                onKeep: (kind, value) =>
                    setState(() => value ? keep.add(kind) : keep.remove(kind)),
                onChoice: (_) {},
                onSave: saved.add,
              ),
            ),
          ),
        ),
      );
      expect(find.text('The server is empty'), findsOneWidget);
      expect(
        find.text('1 series go to the server. 1 stay only on this iPhone.'),
        findsOneWidget,
      );
      // One question, not also a checkbox that could say the opposite.
      expect(find.text('Library & history'), findsNothing);
      await tester.tap(find.text('Start empty on the server'));
      await tester.pump();
      expect(keep, isNot(contains(KeepOnIphone.library)));
      await tester.tap(find.text("Send this iPhone's library"));
      await tester.pump();
      expect(keep, contains(KeepOnIphone.library));
      await tester.tap(find.text('Start sync'));
      await tester.pump();
      expect(saved, [ConnectChoice.useLocal]);
    });

    testWidgets('other branches save their own way without asking', (
      tester,
    ) async {
      final saved = await pump(tester, _analyze([], [_remote(1, 'a')]));
      expect(find.text('Copy the server library'), findsOneWidget);
      expect(find.byType(RadioListTile<ConnectChoice>), findsNothing);
      await tester.ensureVisible(find.text('Start sync'));
      await tester.tap(find.text('Start sync'));
      expect(saved, [ConnectChoice.useServer]);
    });
  });

  testWidgets('starting saves the choice and what stays here, copies in the '
      'background and opens the server library on request', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final engine = _RecordingEngine(SyncStateStore(prefs));
    final mirror = _FakeMirror();
    final watcher = _Watcher();
    final analysis = _analyze([], [_remote(1, 'a'), _remote(2, 'b')]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          connectAnalysisProvider.overrideWith((ref) async => analysis),
          syncEngineProvider.overrideWithValue(engine),
          serverMirrorProvider.overrideWithValue(mirror),
          serverAwayWatcherProvider.overrideWithValue(watcher),
          extensionSuggestionsProvider.overrideWith((ref) async => null),
          syncLibrarySizesProvider.overrideWith(
            (ref) async => (library: 1, server: 1),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const SuwayomiConnectFlow(skipServerStep: true),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Copy the server library'), findsOneWidget);
    expect(find.text('Keep on this iPhone'), findsOneWidget);
    // The reader unticks extensions and keeps downloads on this iPhone.
    await tester.tap(find.text('Extensions'));
    await tester.pump();
    expect(find.text('Downloaded chapters'), findsOneWidget);
    await tester.ensureVisible(find.text('This iPhone'));
    await tester.tap(find.text('This iPhone'));
    await tester.pump();
    await tester.ensureVisible(find.text('Start sync'));
    await tester.tap(find.text('Start sync'));
    await tester.pump();
    await tester.pump();

    final store = SyncStateStore(prefs);
    expect(store.connectChoice, ConnectChoice.useServer);
    expect(store.keeps(KeepOnIphone.library), isTrue);
    expect(store.keeps(KeepOnIphone.stores), isTrue);
    expect(store.keeps(KeepOnIphone.extensions), isFalse);
    expect(store.downloadsTarget, DownloadsTarget.iphone);
    // The server's screens wait until the reader leaves the flow.
    expect(store.serverUi, isFalse);
    expect(mirror.started, 1);
    expect(find.text('Server library ready'), findsOneWidget);
    expect(find.text('2 series'), findsOneWidget);
    // The first sync took one series out of the server library.
    mirror.progress.value = const MirrorProgress(library: MirrorStep.done);
    await tester.pump();
    expect(find.text('1 series'), findsOneWidget);

    await tester.ensureVisible(find.text('Open the server library'));
    await tester.tap(find.text('Open the server library'));
    await tester.pump();
    expect(store.serverUi, isTrue);
    // It may have gone silent while the library was being copied.
    expect(watcher.checks, 1);
  });

  testWidgets('a server that went silent during the copy opens what is on '
      'this iPhone, not an error', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({'onboardingComplete': true});
    final prefs = await SharedPreferences.getInstance();
    final engine = _RecordingEngine(SyncStateStore(prefs));
    final watcher = _Watcher(answers: false);
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        connectAnalysisProvider.overrideWith(
          (ref) async => _analyze([], [_remote(1, 'a')]),
        ),
        syncEngineProvider.overrideWithValue(engine),
        syncSchedulerProvider.overrideWithValue(
          SyncScheduler(engine: engine, serverAnswers: watcher.check),
        ),
        serverMirrorProvider.overrideWithValue(_FakeMirror()),
        serverAwayWatcherProvider.overrideWithValue(watcher),
        extensionSuggestionsProvider.overrideWith((ref) async => null),
        syncLibrarySizesProvider.overrideWith(
          (ref) async => (library: 1, server: 1),
        ),
      ],
    );
    addTearDown(container.dispose);
    final shown = <bool>[];
    container.listen(serverModeProvider, (_, next) => shown.add(next));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const SuwayomiConnectFlow(skipServerStep: true),
        ),
      ),
    );
    await tester.pump();
    await tester.ensureVisible(find.text('Start sync'));
    await tester.tap(find.text('Start sync'));
    await tester.pump();
    await tester.pump();
    container.read(syncControllerProvider);
    engine.onStatus!(const SyncWaitingForServer());
    await tester.ensureVisible(find.text('Open the server library'));
    await tester.tap(find.text('Open the server library'));
    await tester.pump();
    final mode = container.read(serverModeProvider.notifier);
    expect((mode.wanted, mode.away), (true, true));
    expect(shown, isEmpty);
    // Asked at once, and by itself from then on.
    expect(watcher.checks, 1);
  });
}
