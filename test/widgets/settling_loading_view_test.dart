import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/local_collection/data/local_collection_platform.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/local_collection/data/local_mihon_runtime.dart';
import 'package:kuchie/src/features/offline/data/offline_repository.dart';
import 'package:kuchie/src/features/sync/controller/mode_data.dart';
import 'package:kuchie/src/features/sync/controller/server_mirror.dart';
import 'package:kuchie/src/features/sync/controller/server_mode.dart';
import 'package:kuchie/src/features/sync/controller/sync_controller.dart';
import 'package:kuchie/src/features/sync/controller/sync_engine.dart'
    show SyncSeriesError;
import 'package:kuchie/src/features/sync/controller/sync_settling.dart';
import 'package:kuchie/src/features/sync/data/sync_state_store.dart';
import 'package:kuchie/src/features/sync/domain/sync_method.dart';
import 'package:kuchie/src/features/sync/domain/sync_status.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/extensions/custom_extensions.dart';
import 'package:kuchie/src/widgets/server_unauthorized_view.dart';
import 'package:kuchie/src/widgets/server_unreachable_view.dart';
import 'package:kuchie/src/widgets/settling_loading_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Mirror implements ServerMirror {
  @override
  final progress = ValueNotifier(
    const MirrorProgress(extensions: MirrorStep.running),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Status extends SyncController {
  _Status(this._now);

  final SyncStatus _now;

  @override
  SyncOverview build() =>
      SyncOverview(method: SyncMethod.suwayomi, status: _now);

  void show(SyncStatus status) =>
      state = SyncOverview(method: SyncMethod.suwayomi, status: status);
}

final _syncing = 'Still syncing with Suwayomi. This opens by itself.';

void main() {
  test('the copy after connecting counts as syncing until it ends', () async {
    final mirror = _Mirror();
    final container = ProviderContainer.test(
      overrides: [serverMirrorProvider.overrideWithValue(mirror)],
    );
    container.read(serverMirrorProvider);
    final seen = <bool>[];
    container.listen(
      syncSettlingProvider,
      (_, now) => seen.add(now),
      fireImmediately: true,
    );
    mirror.progress.value = const MirrorProgress(extensions: MirrorStep.done);
    await container.pump();
    expect(seen, [true, false]);
  });

  group('an empty list', () {
    Future<_Mirror> show(
      WidgetTester tester, {
      required bool local,
      required MirrorProgress progress,
    }) async {
      final mirror = _Mirror()..progress.value = progress;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            serverMirrorProvider.overrideWithValue(mirror),
            localLibraryActiveProvider.overrideWithValue(local),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Consumer(
              builder: (context, ref, _) {
                ref.watch(serverMirrorProvider);
                return const Scaffold(
                  body: Column(
                    children: [
                      Expanded(
                        child: EmptyUnlessFilling.library(
                          child: Text('No series'),
                        ),
                      ),
                      Expanded(
                        child: EmptyUnlessFilling.extensions(
                          child: Text('No sources'),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pump();
      return mirror;
    }

    const both = MirrorProgress(
      library: MirrorStep.running,
      extensions: MirrorStep.running,
    );

    testWidgets('loads until its own copy is here', (tester) async {
      final mirror = await show(tester, local: true, progress: both);
      expect(find.text('No series'), findsNothing);
      expect(find.text('No sources'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('Syncing…'), findsNWidgets(2));

      mirror.progress.value = both.copyWith(library: MirrorStep.done);
      await tester.pump();
      await tester.pump();
      expect(find.text('No series'), findsOneWidget);
      expect(find.text('No sources'), findsNothing);

      mirror.progress.value = const MirrorProgress(
        library: MirrorStep.done,
        extensions: MirrorStep.done,
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('No sources'), findsOneWidget);
    });

    group('when the server falls silent before all is here', () {
      Future<({_Status status, _Mirror mirror, SyncStateStore store})> show(
        WidgetTester tester, {
        bool local = true,
      }) async {
        SharedPreferences.setMockInitialValues({});
        final store = SyncStateStore(await SharedPreferences.getInstance());
        final mirror = _Mirror()
          ..progress.value = const MirrorProgress(
            library: MirrorStep.failed,
            extensions: MirrorStep.failed,
          );
        final status = _Status(const SyncWaitingForServer());
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              serverMirrorProvider.overrideWithValue(mirror),
              syncStateStoreProvider.overrideWithValue(store),
              syncControllerProvider.overrideWith(() => status),
              localLibraryActiveProvider.overrideWithValue(local),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Consumer(
                builder: (context, ref, _) {
                  ref
                    ..watch(serverMirrorProvider)
                    ..watch(syncControllerProvider);
                  return const Scaffold(
                    body: Column(
                      children: [
                        Expanded(
                          child: EmptyUnlessFilling.library(
                            child: Text('No series'),
                          ),
                        ),
                        Expanded(
                          child: EmptyUnlessFilling.history(
                            child: Text('No history'),
                          ),
                        ),
                        Expanded(
                          child: EmptyUnlessFilling.extensions(
                            child: Text('No sources'),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pump();
        return (status: status, mirror: mirror, store: store);
      }

      const waiting = 'Waiting for the server';

      testWidgets('says that it waits, then loads again', (tester) async {
        final (:status, :mirror, :store) = await show(tester);
        expect(find.text(waiting), findsNWidgets(3));

        // The next cycle: extensions wait for their own turn.
        status.show(const SyncInProgress());
        await tester.pump();
        await tester.pump();
        expect(find.byType(SettlingLoadingView), findsNWidgets(2));

        // Through: there really is nothing.
        await store.recordSuccess(DateTime.now());
        status.show(const SyncIdle());
        mirror.progress.value = const MirrorProgress(
          library: MirrorStep.done,
          extensions: MirrorStep.done,
        );
        await tester.pump();
        await tester.pump();
        for (final empty in ['No series', 'No history', 'No sources']) {
          expect(find.text(empty), findsOneWidget);
        }
      });

      testWidgets('History waits for the reading of a series not compared '
          'yet', (tester) async {
        final (:status, mirror: _, :store) = await show(tester);
        // The series are here, so an empty category is empty.
        await store.recordSuccess(DateTime.now());
        await store.setSeriesErrors({
          'a': SyncSeriesError.interrupted.name,
          'b': SyncSeriesError.requestFailed.name,
        });
        status.show(const SyncWaitingForServer(pending: 1));
        await tester.pump();
        await tester.pump();
        status.show(const SyncInProgress());
        await tester.pump();
        await tester.pump();
        expect(find.text('No series'), findsOneWidget);
        expect(find.text('No history'), findsNothing);

        await store.setSeriesErrors({'b': SyncSeriesError.requestFailed.name});
        status.show(const SyncWaitingForServer());
        await tester.pump();
        await tester.pump();
        expect(find.text('No history'), findsOneWidget);
      });

      testWidgets("but the server's own lists are whole", (tester) async {
        await show(tester, local: false);
        expect(find.text(waiting), findsNothing);
      });

      testWidgets('and a library kept apart is whole', (tester) async {
        final (:status, mirror: _, :store) = await show(tester);
        await store.setKeeps(KeepOnIphone.library, false);
        status.show(const SyncWaitingForServer(pending: 1));
        await tester.pump();
        await tester.pump();
        status.show(const SyncIdle());
        await tester.pump();
        status.show(const SyncWaitingForServer());
        await tester.pump();
        await tester.pump();
        expect(find.text('No series'), findsOneWidget);
      });
    });

    testWidgets("of the server's own is empty, also during the copy", (
      tester,
    ) async {
      await show(tester, local: false, progress: both);
      expect(find.text('No series'), findsOneWidget);
      expect(find.text('No sources'), findsOneWidget);
    });
  });

  group('a source that is not ready', () {
    Future<(Object?, int)> ask(
      WidgetTester tester,
      Object error, {
      bool Function()? syncing,
      int failures = 100,
    }) async {
      var asked = 0;
      Object? result;
      unawaited(
        untilReady(
          () async => asked++ < failures ? throw error : 'page',
          syncing: syncing ?? () => false,
          wanted: () => true,
        ).then<void>(
          (value) => result = value,
          onError: (Object error) => result = error,
        ),
      );
      await tester.pump(const Duration(minutes: 5));
      for (var i = 0; i < 60 && result == null; i++) {
        await tester.pump(const Duration(seconds: 8));
      }
      return (result, asked);
    }

    testWidgets('is asked again instead of failing', (tester) async {
      expect(await ask(tester, TimeoutException('slow'), failures: 2), (
        'page',
        3,
      ));
    });

    testWidgets('fails in the end when nothing syncs', (tester) async {
      final (result, asked) = await ask(tester, TimeoutException('slow'));
      expect((result.runtimeType, asked), (TimeoutException, 3));
    });

    testWidgets('waits for the whole sync', (tester) async {
      expect(
        await ask(
          tester,
          StateError('The source is unavailable.'),
          syncing: () => true,
          failures: 9,
        ),
        ('page', 10),
      );
    });

    testWidgets('a site that refused fails at once, also in a sync', (
      tester,
    ) async {
      const refused = MihonRuntimeException('No.', detail: 'HTTP error 403');
      expect(await ask(tester, refused, syncing: () => true), (refused, 1));
    });
  });

  testWidgets('a page that fails during a sync loads until the sync is done', (
    tester,
  ) async {
    final mirror = _Mirror();
    var answers = 0;
    final page = FutureProvider.autoDispose<String>((ref) async {
      answers++;
      throw StateError('The source is unavailable.');
    }, retry: (_, _) => null);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          serverMirrorProvider.overrideWithValue(mirror),
          localLibraryActiveProvider.overrideWithValue(false),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                ref.watch(serverMirrorProvider);
                return ref
                    .watch(page)
                    .showUiWhenData(
                      context,
                      Text.new,
                      refresh: () => ref.invalidate(page),
                    );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('The source is unavailable.'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    expect(find.text(_syncing), findsOneWidget);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(seconds: 8));
    }
    expect(find.text('The source is unavailable.'), findsNothing);
    expect(answers, greaterThan(3));

    // The sync ends: asked once more, and now the error counts.
    final before = answers;
    mirror.progress.value = const MirrorProgress(extensions: MirrorStep.done);
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(answers, before + 1);
    expect(find.text('The source is unavailable.'), findsOneWidget);
    await tester.pump(const Duration(minutes: 1));
    expect(answers, before + 1);
  });

  group('a page of a server that did not answer', () {
    var answers = 0;

    /// Fails until asked [works] times.
    Future<_Watcher> show(WidgetTester tester, {int works = 99}) async {
      answers = 0;
      final watcher = _Watcher();
      final page = FutureProvider.autoDispose<String>((ref) async {
        if (++answers < works) throw const SocketException('refused');
        return 'page';
      }, retry: (_, _) => null);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localCopyStandsByProvider.overrideWithValue(true),
            serverAwayWatcherProvider.overrideWithValue(watcher),
            offlineCatalogAvailableProvider.overrideWith((ref) async => false),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => ref
                    .watch(page)
                    .showUiWhenData(
                      context,
                      Text.new,
                      refresh: () => ref.invalidate(page),
                    ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.byType(ServerUnreachableView), findsNothing);
      expect(find.byType(SettlingLoadingView), findsOneWidget);
      expect((answers, watcher.asked), (1, 1));
      return watcher;
    }

    testWidgets('loads on, and opens once the server answers', (tester) async {
      final watcher = await show(tester, works: 2);
      watcher.answer.complete(true);
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.text('page'), findsOneWidget);
    });

    testWidgets('fails after one more try if only the page does not', (
      tester,
    ) async {
      final watcher = await show(tester);
      watcher.answer.complete(true);
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.byType(ServerUnreachableView), findsOneWidget);
      await tester.pump(const Duration(minutes: 1));
      expect(answers, 2);
    });

    testWidgets('fails if the server stays silent', (tester) async {
      final watcher = await show(tester);
      watcher.answer.complete(false);
      await tester.pump();
      await tester.pump();
      expect(find.byType(ServerUnreachableView), findsOneWidget);
      expect(answers, 1);
    });
  });

  group('a page of a server that refused the login', () {
    late NotifierProvider<_Mode, bool> here;
    late WidgetRef app;

    Future<_Watcher> show(WidgetTester tester, {required bool copy}) async {
      final watcher = _Watcher();
      here = NotifierProvider<_Mode, bool>(_Mode.new);
      final page = FutureProvider.autoDispose<String>(
        (ref) async => throw OperationException(
          graphqlErrors: const [GraphQLError(message: 'Unauthorized')],
        ),
        retry: (_, _) => null,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localCopyStandsByProvider.overrideWith((ref) => !ref.watch(here)),
            localLibraryActiveProvider.overrideWith((ref) => ref.watch(here)),
            serverAwayWatcherProvider.overrideWithValue(watcher),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  app = ref;
                  return ref
                      .watch(page)
                      .showUiWhenData(
                        context,
                        Text.new,
                        refresh: () => ref.invalidate(page),
                      );
                },
              ),
            ),
          ),
        ),
      );
      app.read(here.notifier).set(copy);
      await tester.pump();
      await tester.pump();
      return watcher;
    }

    testWidgets('never shows a lock before the copy takes its place', (
      tester,
    ) async {
      final watcher = await show(tester, copy: false);
      expect(watcher.asked, 1);
      app.read(here.notifier).set(true);
      watcher.answer.complete(false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(ServerUnauthorizedView), findsNothing);
      expect(find.byType(SettlingLoadingView), findsOneWidget);
    });

    testWidgets('nor when the copy took over before the refusal came', (
      tester,
    ) async {
      final watcher = await show(tester, copy: true);
      // A slow phone takes a while to read its copy.
      await tester.pump(const Duration(seconds: 8));
      expect(find.byType(ServerUnauthorizedView), findsNothing);
      expect(find.byType(SettlingLoadingView), findsOneWidget);
      expect(watcher.asked, 0);
      // It never loads for good.
      await tester.pump(const Duration(seconds: 3));
      expect(find.byType(ServerUnauthorizedView), findsOneWidget);
    });
  });

  test("the other mode's list is not shown after a switch", () async {
    final local = NotifierProvider<_Mode, bool>(_Mode.new);
    final server = Completer<List<String>>();
    final list = FutureProvider<List<String>?>((ref) async {
      final here = ref.watch(local);
      return ofMode(here ? ['local'] : await server.future, local: here);
    });
    final shown = Provider(
      (ref) => onlyOfMode(ref.watch(list), local: ref.watch(local)),
    );
    final container = ProviderContainer.test();
    container.listen(shown, (_, _) {});
    await container.read(list.future);
    expect(container.read(shown).value, ['local']);
    container.read(local.notifier).set(false);
    await container.pump();
    expect(container.read(shown).hasValue, isFalse);
    expect(container.read(shown).isLoading, isTrue);
    server.complete(['server']);
    await container.read(list.future);
    expect(container.read(shown).value, ['server']);
  });
}

class _Watcher extends Fake implements ServerAwayWatcher {
  final answer = Completer<bool>();
  int asked = 0;

  @override
  Future<bool> check() {
    asked++;
    return answer.future;
  }
}

class _Mode extends Notifier<bool> {
  @override
  bool build() => true;

  void set(bool local) => state = local;
}
