// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/db_keys.dart';
import 'package:kuchie/src/features/browse_center/data/source_repository/source_repository.dart';
import 'package:kuchie/src/features/browse_center/domain/filter/filter_model.dart';
import 'package:kuchie/src/features/browse_center/domain/manga_page/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/browse_center/domain/manga_page/manga_page.dart';
import 'package:kuchie/src/features/browse_center/domain/source/source_model.dart';
import 'package:kuchie/src/features/browse_center/domain/source_preference/source_preference.dart';
import 'package:kuchie/src/features/browse_center/presentation/source_manga_list/source_manga_list_screen.dart';
import 'package:kuchie/src/features/browse_center/presentation/source_preference/source_preference_screen.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/reader_screen.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/ai_translate_screen.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/clean_model_screen.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/google_cloud_screen.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_translation_options.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_translation_service.dart';
import 'package:kuchie/src/features/settings/presentation/reader/reader_settings_screen.dart';
import 'package:kuchie/src/features/settings/presentation/reader/widgets/reader_translation/reader_translation_page.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/global_providers/package_info.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/routes/navigation.dart';
import 'package:kuchie/src/routes/router_config.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Back leads to the page before, in the app's own routes on an iPhone.
void main() {
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> back(WidgetTester tester, {required bool swipe}) async {
    if (swipe) {
      await tester.timedDragFrom(
        const Offset(4, 500),
        const Offset(300, 0),
        const Duration(milliseconds: 200),
      );
    } else {
      await tester.tap(find.byTooltip('Back').last);
    }
    await settle(tester);
  }

  void onIPhone(
    String name,
    Future<void> Function(WidgetTester tester, GoRouter router) body, {
    SourceRepository? sources,
  }) => testWidgets(name, (tester) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({
      DBKeys.onboardingComplete.name: true,
    });
    final prefs = await SharedPreferences.getInstance();
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        packageInfoProvider.overrideWithValue(
          PackageInfo(
            appName: 'Kuchie',
            packageName: 'kuchie',
            version: '1.0.0',
            buildNumber: '1',
          ),
        ),
        pageTranslationCapabilitiesProvider.overrideWith(
          (ref) async => PageTranslationCapabilities.none,
        ),
        if (sources != null)
          sourceRepositoryProvider.overrideWithValue(sources),
      ],
    );
    final router = GoRouter(
      navigatorKey: rootNavigatorKey,
      initialLocation: '/more',
      routes: [
        ...$appRoutes,
        localSettingsRoute(
          localReaderSettingsLocation,
          const ReaderSettingsScreen(),
        ),
      ],
    );
    try {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: ThemeData(platform: TargetPlatform.iOS),
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await settle(tester);
      await body(tester, router);
    } finally {
      debugDefaultTargetPlatformOverride = null;
      await tester.pumpWidget(const SizedBox());
      router.dispose();
      container.dispose();
    }
  });

  for (final (page, type) in [
    ('google', GoogleCloudScreen),
    ('ai', AiTranslateScreen),
    ('clean', CleanModelScreen),
  ]) {
    onIPhone('from $page, opened over the reader, to Translation', (
      tester,
      router,
    ) async {
      unawaited(router.push<void>('/manga/1'));
      await settle(tester);
      unawaited(router.push<void>('/manga/1/chapter/1'));
      await settle(tester);
      final reader = tester.element(find.byType(ReaderScreen));
      unawaited(
        showPageTranslationSheet(
          reader,
          onAllSettings: () => const ReaderSettingsRoute(
            section: ReaderSettingsSection.translation,
          ).push<void>(reader),
        ),
      );
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('translation-all-settings')));
      await settle(tester);

      for (final swipe in [false, true]) {
        final translation = tester.element(find.byType(ReaderTranslationPage));
        if (page == 'clean') {
          unawaited(
            openDetailOnce(
              translation,
              CleanModelScreen,
              () => AppPageRoute<void>(
                builder: (_) => const CleanModelScreen(lamaFits: true),
              ),
            ),
          );
        } else {
          final setUp = find.byKey(ValueKey('translation-$page-setup'));
          await Scrollable.ensureVisible(tester.element(setUp), alignment: 0.5);
          await settle(tester);
          await tester.tap(setUp);
        }
        await settle(tester);
        expect(find.byType(type), findsOneWidget);

        await back(tester, swipe: swipe);
        expect(find.byType(type), findsNothing);
        expect(
          find.byType(ReaderTranslationPage),
          findsOneWidget,
          reason: swipe ? 'swiped' : 'tapped',
        );
      }
      await back(tester, swipe: false);
      expect(find.byType(ReaderTranslationPage), findsNothing);
      expect(find.byType(ReaderScreen), findsOneWidget);
    });
  }

  // A second back while the page still slides away closed Translation too.
  for (final (page, type) in [
    ('google', GoogleCloudScreen),
    ('ai', AiTranslateScreen),
    ('clean', CleanModelScreen),
  ]) {
    for (final first in ['tapped', 'swiped', 'closed by itself']) {
      for (final swipe in [false, true]) {
        onIPhone('from $page, $first and ${swipe ? 'swiped' : 'tapped'} at '
            'once, to Translation', (tester, router) async {
          unawaited(router.push<void>('/manga/1/chapter/1'));
          await settle(tester);
          unawaited(
            const ReaderSettingsRoute(
              section: ReaderSettingsSection.translation,
            ).push<void>(tester.element(find.byType(ReaderScreen))),
          );
          await settle(tester);

          for (final gap in [60, 200, 350]) {
            unawaited(
              openDetailOnce(
                tester.element(find.byType(ReaderTranslationPage)),
                type,
                () => AppPageRoute<void>(
                  builder: (_) => switch (page) {
                    'google' => const GoogleCloudScreen(),
                    'ai' => const AiTranslateScreen(),
                    _ => const CleanModelScreen(lamaFits: true),
                  },
                ),
              ),
            );
            await settle(tester);
            expect(find.byType(type), findsOneWidget);

            Future<void> go({required bool swipe}) => swipe
                ? tester.timedDragFrom(
                    const Offset(4, 500),
                    const Offset(300, 0),
                    const Duration(milliseconds: 100),
                  )
                : tester.tapAt(const Offset(28, 28));
            if (first == 'closed by itself') {
              unawaited(
                Navigator.of(tester.element(find.byType(type))).maybePop(),
              );
            } else {
              await go(swipe: first == 'swiped');
            }
            await tester.pump();
            await tester.pump(Duration(milliseconds: gap));
            await go(swipe: swipe);
            await settle(tester);
            expect(find.byType(type), findsNothing);
            expect(
              find.byType(ReaderTranslationPage),
              findsOneWidget,
              reason: '$gap ms',
            );
          }

          // Once it is gone, back works right away.
          await back(tester, swipe: swipe);
          expect(find.byType(ReaderTranslationPage), findsNothing);
          expect(find.byType(ReaderScreen), findsOneWidget);
        });
      }
    }
  }

  // More › Reader › Translation. More's Reader row opens above the tabs, and
  // one swipe on these pages closed Translation with them.
  for (final reader in [
    localReaderSettingsLocation,
    const ReaderSettingsRoute().location,
  ]) {
    for (final (page, type) in [
      ('google', GoogleCloudScreen),
      ('ai', AiTranslateScreen),
      ('clean', CleanModelScreen),
    ]) {
      onIPhone('from $page, opened in $reader, to Translation', (
        tester,
        router,
      ) async {
        unawaited(router.push<void>(reader));
        await settle(tester);
        final row = find.descendant(
          of: find.byType(ReaderSettingsScreen),
          matching: find.text('Translation'),
        );
        await tester.scrollUntilVisible(
          row,
          200,
          scrollable: find
              .descendant(
                of: find.byType(ReaderSettingsScreen),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await Scrollable.ensureVisible(tester.element(row), alignment: 0.5);
        await settle(tester);
        await tester.tap(row);
        await settle(tester);

        Future<void> swipe() => tester.timedDragFrom(
          const Offset(4, 500),
          const Offset(300, 0),
          const Duration(milliseconds: 100),
        );
        for (final how in [
          'tapped',
          'swiped',
          'tapped twice',
          'swiped twice',
          'swiped and tapped',
          'tapped and swiped',
        ]) {
          unawaited(
            openDetailOnce(
              tester.element(find.byType(ReaderTranslationPage)),
              type,
              () => AppPageRoute<void>(
                builder: (_) => switch (page) {
                  'google' => const GoogleCloudScreen(),
                  'ai' => const AiTranslateScreen(),
                  _ => const CleanModelScreen(lamaFits: true),
                },
              ),
            ),
          );
          await settle(tester);
          expect(find.byType(type), findsOneWidget);
          // The same button both times: it slides away under the finger.
          final press = tester
              .widget<BackButton>(
                find.descendant(
                  of: find.byType(type),
                  matching: find.byType(BackButton),
                ),
              )
              .onPressed!;
          final tapFirst = how.startsWith('tapped');
          tapFirst ? press() : await swipe();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 60));
          if (how.endsWith('and tapped') || how == 'tapped twice') press();
          if (how.endsWith('and swiped') || how == 'swiped twice') {
            await swipe();
          }
          await settle(tester);
          expect(find.byType(type), findsNothing, reason: how);
          expect(
            find.byType(ReaderTranslationPage),
            findsOneWidget,
            reason: how,
          );
        }

        // Then Reader, by a swipe as well.
        await back(tester, swipe: true);
        expect(find.byType(ReaderTranslationPage), findsNothing);
        expect(find.byType(ReaderSettingsScreen), findsOneWidget);
        await back(tester, swipe: true);
        expect(find.byType(ReaderSettingsScreen), findsNothing);
      });
    }
  }

  group('from a source\'s settings', () {
    late _Sources sources;
    setUp(() => sources = _Sources());

    Future<void> openSettings(WidgetTester tester) async {
      await tester.tap(find.byTooltip('More').last);
      await settle(tester);
      await tester.tap(find.text('Settings').last);
      await settle(tester);
      expect(find.byType(SourcePreferenceScreen), findsOneWidget);
    }

    for (final change in [false, true]) {
      onIPhone(
        change ? 'to the source, loaded again' : 'to the source as it was',
        (tester, router) async {
          const source = SourceTypeRoute(
            sourceId: '1',
            sourceType: SourceType.POPULAR,
          );
          unawaited(router.push<void>(source.location));
          await settle(tester);
          expect(find.byType(SourceMangaListScreen), findsOneWidget);
          final asked = sources.lists;

          for (final swipe in [false, true]) {
            await openSettings(tester);
            if (change && !swipe) {
              await tester.tap(find.byType(Switch));
              await settle(tester);
              expect(sources.on, isTrue);
              expect(sources.lists, asked, reason: 'not while still there');
            }
            await back(tester, swipe: swipe);
            expect(find.byType(SourcePreferenceScreen), findsNothing);
            expect(find.byType(SourceMangaListScreen), findsOneWidget);
            expect(sources.lists, asked + (change ? 1 : 0));
          }
        },
        sources: _Proxy(() => sources),
      );
    }
  });
}

/// The repository of the test that runs.
class _Proxy extends Fake implements SourceRepository {
  _Proxy(this.sources);

  final SourceRepository Function() sources;

  @override
  Future<SourceDto?> getSource(String sourceId) =>
      sources().getSource(sourceId);

  @override
  Future<List<SourceDto>?> getSourceList() => sources().getSourceList();

  @override
  Future<List<Filter>?> getSourceFilter(String sourceId) =>
      sources().getSourceFilter(sourceId);

  @override
  Future<List<SourcePreference>?> getSourcePreference(String sourceId) =>
      sources().getSourcePreference(sourceId);

  @override
  Future<void> updateSourcePreferenceById(
    String sourceId,
    SourcePreferenceChange change,
  ) => sources().updateSourcePreferenceById(sourceId, change);

  @override
  Future<MangaPage?> fetchSourceManga({
    required String sourceId,
    required SourceType sourceType,
    required int page,
    String? query,
    List<FilterChange>? filters,
  }) => sources().fetchSourceManga(
    sourceId: sourceId,
    sourceType: sourceType,
    page: page,
  );
}

class _Sources extends Fake implements SourceRepository {
  int lists = 0;
  bool on = false;

  final _source = SourceDto.fromJson({
    '__typename': 'SourceType',
    'displayName': 'Lantern',
    'homeUrl': null,
    'iconUrl': '',
    'id': '1',
    'isConfigurable': true,
    'contentWarning': 'SAFE',
    'lang': 'en',
    'name': 'Lantern',
    'supportsLatest': true,
    'meta': const <Object>[],
    'extension': {
      '__typename': 'ExtensionType',
      'pkgName': 'lantern',
      'repo': null,
      'isObsolete': false,
    },
  });

  @override
  Future<SourceDto?> getSource(String sourceId) async => _source;

  @override
  Future<List<SourceDto>?> getSourceList() async => [_source];

  @override
  Future<List<Filter>?> getSourceFilter(String sourceId) async => null;

  @override
  Future<List<SourcePreference>?> getSourcePreference(String sourceId) async =>
      [
        SourcePreference.fromJson({
          '__typename': 'SwitchPreference',
          'key': 'raw',
          'summary': null,
          'switchTitle': 'Raw pages',
          'switchValue': on,
          'switchDefaultValue': false,
        }),
      ];

  @override
  Future<void> updateSourcePreferenceById(
    String sourceId,
    SourcePreferenceChange change,
  ) async => on = change.switchState!;

  @override
  Future<MangaPage?> fetchSourceManga({
    required String sourceId,
    required SourceType sourceType,
    required int page,
    String? query,
    List<FilterChange>? filters,
  }) async {
    lists++;
    return Fragment$SourceMangaPage(hasNextPage: false, mangas: const []);
  }
}
