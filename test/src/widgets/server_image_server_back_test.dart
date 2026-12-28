import 'dart:io';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/auth/data/auth_credentials_store.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/reader_page_loader.dart';
import 'package:kuchie/src/features/offline/data/server_reachability.dart';
import 'package:kuchie/src/features/settings/data/server_connection/basic_auth_credentials.dart';
import 'package:kuchie/src/features/sync/controller/server_mode.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/cover_cache/cover_cache.dart';
import 'package:kuchie/src/widgets/server_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../features/manga_book/reader/reader_test_fixtures.dart';

/// A chapter read while the server restarted kept its failed pages: they
/// waited for a tap on Retry long after the server was back.
void main() {
  late _Pages pages;
  late _Watcher watcher;
  late ProviderContainer container;

  Future<void> open(
    WidgetTester tester, {
    bool answers = false,
    Object error = const SocketException('silent'),
    List<String>? covers,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    pages = _Pages(error);
    watcher = _Watcher(answers: answers);
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authCredentialsStoreProvider.overrideWith(_Session.new),
        credentialsProvider.overrideWith(_NoCredentials.new),
        serverPageCacheManagerProvider.overrideWithValue(pages),
        coverCacheManagerProvider.overrideWithValue(pages),
        serverAwayWatcherProvider.overrideWithValue(watcher),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: StillLoaders(
            child: Scaffold(
              body: Column(
                children: [
                  for (final cover in covers ?? const <String>[])
                    Expanded(child: ServerImage(imageUrl: cover)),
                  for (final page in [
                    if (covers == null) ...[0, 1],
                  ])
                    Expanded(
                      child: ServerImage(
                        imageUrl: '/api/v1/manga/1/chapter/1/page/$page',
                        showReloadButton: true,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    // Each page tries again by itself after 1, 2 and 4 seconds.
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
  }

  testWidgets('pages load by themselves once the server is back', (
    tester,
  ) async {
    await open(tester);
    expect(find.byType(ReaderPageError), findsNWidgets(2));
    expect((pages.asked, watcher.asked), (8, 2));

    container.read(serverReturnsProvider.notifier).mark();
    await tester.pump();
    await tester.pump();
    expect(pages.asked, 10);
  });

  testWidgets('a server that answers after all: one more try, not a loop', (
    tester,
  ) async {
    await open(tester, answers: true);
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect((pages.asked, watcher.asked), (10, 2));
  });

  testWidgets('a page the server refuses does not count as silence', (
    tester,
  ) async {
    await open(tester, error: const HttpExceptionWithStatus(500, 'refused'));
    expect(find.byType(ReaderPageError), findsNWidgets(2));
    expect(watcher.asked, 0);
  });

  group('covers', () {
    int unanswered() => container.read(unansweredRequestsProvider);

    testWidgets('each tells once that the server did not answer', (
      tester,
    ) async {
      await open(
        tester,
        covers: ['/api/v1/manga/1/thumbnail', '/api/v1/manga/2/thumbnail'],
      );
      expect(unanswered(), 2);
      // Nor when it is tried again.
      container.read(serverReturnsProvider.notifier).mark();
      await tester.pump();
      await tester.pump();
      expect((pages.asked, unanswered()), (4, 2));
    });

    testWidgets('one the server refuses tells nothing', (tester) async {
      await open(
        tester,
        covers: ['/api/v1/manga/1/thumbnail'],
        error: const HttpExceptionWithStatus(404, 'none'),
      );
      expect((pages.asked, unanswered()), (1, 0));
    });

    testWidgets('one from a site says nothing about the server', (
      tester,
    ) async {
      await open(tester, covers: ['https://site.example/cover.jpg']);
      expect((pages.asked, unanswered()), (1, 0));
    });
  });
}

class _Pages extends Fake implements CacheManager {
  _Pages(this.error);

  final Object error;
  int asked = 0;

  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) {
    asked++;
    return Stream.error(error);
  }

  @override
  Future<void> removeFile(String key) async {}
}

class _Watcher extends Fake implements ServerAwayWatcher {
  _Watcher({required this.answers});

  final bool answers;
  int asked = 0;

  @override
  Future<bool> check() async {
    asked++;
    return answers;
  }
}

class _Session extends AuthCredentialsStore {
  @override
  Future<AuthCredentialsState> build() async => const AuthCredentialsState();
}

class _NoCredentials extends Credentials {
  @override
  Future<String?> build() async => null;
}
