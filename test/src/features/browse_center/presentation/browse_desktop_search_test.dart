// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/account/data/account_providers.dart';
import 'package:kuchie/src/features/browse_center/data/extension_repository/extension_repository.dart';
import 'package:kuchie/src/features/browse_center/domain/extension/extension_model.dart';
import 'package:kuchie/src/features/browse_center/domain/source/source_model.dart';
import 'package:kuchie/src/features/browse_center/presentation/browse/browse_screen.dart';
import 'package:kuchie/src/features/browse_center/presentation/extension/controller/extension_controller.dart';
import 'package:kuchie/src/features/browse_center/presentation/extension/extension_screen.dart';
import 'package:kuchie/src/features/browse_center/presentation/source/controller/source_controller.dart';
import 'package:kuchie/src/features/browse_center/presentation/source/source_screen.dart';
import 'package:kuchie/src/features/library/presentation/category/controller/edit_category_controller.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_controller.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_manga_list.dart';
import 'package:kuchie/src/features/migration/controller/bulk_migration_providers.dart';
import 'package:kuchie/src/features/migration/presentation/screens/migration_source_picker_screen.dart';
import 'package:kuchie/src/features/quick_open/presentation/unified_search/desktop_search_field.dart';
import 'package:kuchie/src/features/tracking/data/tracker_repository.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/graphql/__generated__/schema.graphql.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/desktop/desktop_top_bar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/fake_extension_repository.dart';
import '../../../../helpers/legacy_account_access.dart';
import '../../../../helpers/unreachable_server_stubs.dart';

const _desktop = Size(1400, 980);

SourceDto _src({required String id, required String name}) =>
    SourceDto.fromJson({
      'displayName': name,
      'iconUrl': '',
      'id': id,
      'isConfigurable': false,
      'contentWarning': 'SAFE',
      'lang': 'en',
      'name': name,
      'supportsLatest': false,
      '__typename': 'SourceType',
      'meta': const [],
      'extension': {
        'pkgName': 'pkg',
        'repo': 'repo',
        'isObsolete': false,
        '__typename': 'ExtensionType',
      },
    });

Extension _ext({required String pkg, required String name}) => Extension(
  hasUpdate: false,
  iconUrl: '',
  isInstalled: false,
  contentWarning: Enum$ContentWarning.SAFE,
  isObsolete: false,
  lang: 'en',
  name: name,
  pkgName: pkg,
  versionCodeLong: '1',
  versionName: '1.0',
);

Future<ProviderContainer> _pumpBrowse(
  WidgetTester tester, {
  required Size size,
  int tab = 0,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final sources = [
    _src(id: '1', name: 'Asura Scans'),
    _src(id: '2', name: 'Flame Scans'),
  ];
  final extensions = [
    _ext(pkg: 'a', name: 'Alpha Extension'),
    _ext(pkg: 'b', name: 'Beta Extension'),
  ];
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      settledAccountAccessProvider.overrideWithValue(legacyAccountAccess),
      extensionRepositoryProvider.overrideWithValue(FakeExtensionRepository()),
      libraryMangaListProvider.overrideWith((ref) async => []),
      libraryTagListProvider.overrideWithValue(const AsyncData(<String>[])),
      visibleCategoryListProvider.overrideWithValue(const AsyncData([])),
      loggedInTrackersProvider.overrideWithValue(const AsyncData([])),
      sourceListProvider.overrideWith((ref) async => <SourceDto>[]),
      sourceMapFilteredProvider.overrideWithValue(
        AsyncData(<String, List<SourceDto>>{'en': sources}),
      ),
      pinnedSourcesProvider.overrideWithValue(const <SourceDto>[]),
      searchableSourcesProvider.overrideWithValue(
        const AsyncData(<SourceDto>[]),
      ),
      extensionMapFilteredProvider.overrideWithValue(
        AsyncData(<String, List<Extension>>{'en': extensions}),
      ),
      librarySourceGroupsProvider.overrideWith((ref) async => []),
      ...unreachableServerStubs,
    ],
  );
  addTearDown(container.dispose);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(const MethodChannel('window_manager'), (
        call,
      ) async {
        if (call.method == 'isMaximized') return false;
        return null;
      });
  addTearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('window_manager'), null),
  );
  Widget browse() => BrowseScreen(
    currentIndex: tab,
    onDestinationSelected: (_) {},
    children: const [
      SourceScreen(),
      ExtensionScreen(),
      MigrationSourcePickerBody(hideInnerSearchOnDesktop: true),
    ],
  );
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        // Native desktop draws the toolbar in the shell bar above the
        // page; narrower surfaces keep the page on its own.
        builder: (context, state) => showsMergedTopBar(context)
            ? Scaffold(
                body: Column(
                  children: [
                    const DesktopTopBar(),
                    Expanded(child: browse()),
                  ],
                ),
              )
            : browse(),
      ),
      GoRoute(
        path: '/global-search',
        builder: (context, state) => Scaffold(
          appBar: AppBar(),
          body: Text('Everywhere: ${state.uri.queryParameters}'),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Finder _topField() => find.descendant(
  of: find.byType(DesktopSearchField),
  matching: find.byType(TextField),
);

/// Unmounts the tree while its container is still alive, so the search
/// field's deferred focus-node unregister reads a live provider instead of
/// throwing on the disposed container in the next test.
Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pumpAndSettle();
}

void main() {
  group('Browse desktop search', () {
    testWidgets('top box filters the Sources list live', (tester) async {
      final container = await _pumpBrowse(tester, size: _desktop);
      expect(tester.takeException(), isNull);

      expect(find.text('Asura Scans'), findsOneWidget);
      expect(find.text('Flame Scans'), findsOneWidget);

      final field = tester.widget<TextField>(_topField());
      expect(field.decoration?.hintText, 'Search sources...');

      await tester.enterText(_topField(), 'asura');
      await tester.pump();
      expect(tester.takeException(), isNull);

      expect(container.read(sourceSearchQueryProvider), 'asura');
      expect(find.text('Asura Scans'), findsOneWidget);
      expect(find.text('Flame Scans'), findsNothing);

      await _unmount(tester);
    });
  });

  group('Enter while filtering', () {
    final everywhere = find.textContaining('Everywhere:');

    Future<void> openSearch(WidgetTester tester) async {
      await tester.tap(find.byIcon(FluentIcons.search_24_regular).first);
      await tester.pumpAndSettle();
    }

    Future<void> enter(WidgetTester tester) async {
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
    }

    testWidgets('looks for the title in every source, on a phone', (
      tester,
    ) async {
      final container = await _pumpBrowse(tester, size: const Size(400, 850));
      await openSearch(tester);
      await tester.enterText(find.byType(TextField), '  asura ');
      await tester.pumpAndSettle();
      expect(find.text('Asura Scans'), findsOneWidget);
      expect(find.text('Flame Scans'), findsNothing);
      expect(everywhere, findsNothing);

      await enter(tester);
      expect(
        find.text('Everywhere: {query: asura, every-source: true}'),
        findsOneWidget,
      );
      // The list is as it was left.
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(container.read(sourceSearchQueryProvider), '  asura ');
      expect(find.text('Flame Scans'), findsNothing);
      await _unmount(tester);
    });

    testWidgets('does nothing without a title', (tester) async {
      await _pumpBrowse(tester, size: const Size(400, 850));
      await openSearch(tester);
      await tester.enterText(find.byType(TextField), '   ');
      await enter(tester);
      expect(everywhere, findsNothing);
      await _unmount(tester);
    });

    testWidgets('only filters on the other tabs', (tester) async {
      await _pumpBrowse(tester, size: const Size(400, 850), tab: 1);
      await openSearch(tester);
      await tester.enterText(find.byType(TextField), 'alpha');
      await enter(tester);
      expect(everywhere, findsNothing);
      expect(find.text('Alpha Extension'), findsOneWidget);
      expect(find.text('Beta Extension'), findsNothing);
      await _unmount(tester);
    });

    testWidgets('looks in every source from the box on top too', (
      tester,
    ) async {
      await _pumpBrowse(tester, size: _desktop);
      await tester.enterText(_topField(), 'asura');
      await tester.pumpAndSettle();
      await enter(tester);
      expect(
        find.text('Everywhere: {query: asura, every-source: true}'),
        findsOneWidget,
      );
      await _unmount(tester);
    });
  });

  testWidgets('a swipe changes the bar buttons before it ends', (tester) async {
    await _pumpBrowse(tester, size: const Size(400, 850));
    // The add-extension button, whose menu holds the stores.
    final stores = find.byTooltip('Extensions');
    expect(stores, findsNothing);

    final swipe = await tester.startGesture(const Offset(380, 500));
    await swipe.moveBy(const Offset(-40, 0));
    await swipe.moveBy(const Offset(-240, 0));
    await tester.pump();
    expect(stores, findsOneWidget, reason: 'the finger is still down');

    await swipe.up();
    await tester.pumpAndSettle();
    expect(stores, findsOneWidget);
    await _unmount(tester);
  });
}
