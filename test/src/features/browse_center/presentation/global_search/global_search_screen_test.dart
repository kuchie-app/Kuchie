// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/enum.dart';
import 'package:kuchie/src/features/browse_center/domain/source/source_model.dart';
import 'package:kuchie/src/features/browse_center/presentation/global_search/controller/source_quick_search_controller.dart';
import 'package:kuchie/src/features/browse_center/presentation/global_search/global_search_screen.dart';
import 'package:kuchie/src/features/browse_center/presentation/source/controller/source_controller.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/routes/navigation.dart';
import 'package:kuchie/src/utils/platform/platform_runtime.dart';
import 'package:kuchie/src/widgets/desktop/desktop_top_bar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

SourceDto _source({required String id, required String name}) =>
    SourceDto.fromJson({
      'displayName': name,
      'iconUrl': '',
      'id': id,
      'isConfigurable': false,
      'contentWarning': 'SAFE',
      'lang': 'en',
      'name': name,
      'supportsLatest': true,
      '__typename': 'SourceType',
      'meta': [],
      'extension': {
        'pkgName': 'pkg',
        'repo': 'repo',
        'isObsolete': false,
        '__typename': 'ExtensionType',
      },
    });

class _AllScope extends GlobalSearchScope {
  @override
  GlobalSearchSourceFilter? build() => GlobalSearchSourceFilter.all;
}

/// The user keeps the search to pinned sources.
class _SavedScope extends GlobalSearchScope {
  @override
  GlobalSearchSourceFilter? build() => GlobalSearchSourceFilter.pinned;

  @override
  void update(GlobalSearchSourceFilter? value) => state = value;
}

typedef _SourceResult = ({
  SourceDto source,
  Future<List<MangaDto>> Function() search,
});

const _query = 'Solo Leveling';

GoRouter _router({
  required bool fromSuggestion,
  bool everySource = false,
}) => GoRouter(
  initialLocation: '/home',
  routes: [
    GoRoute(
      path: '/home',
      builder: (context, state) => Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () => openGlobalSearch(
              context,
              query: _query,
              fromSuggestion: fromSuggestion,
              everySource: everySource,
            ),
            child: const Text('open search'),
          ),
        ),
      ),
    ),
    GoRoute(
      path: '/global-search',
      // Native desktop draws the search box in the shell bar above the
      // page. The body is keyed like the shells' so a breakpoint toggle
      // moves the page instead of remounting it.
      builder: (context, state) => Scaffold(
        body: Builder(
          builder: (context) => Column(
            children: [
              if (showsMergedTopBar(context)) const DesktopTopBar(),
              Expanded(
                key: const ValueKey('searchPage'),
                child: GlobalSearchScreen(
                  initialQuery: state.uri.queryParameters['query'],
                  fromSuggestion:
                      state.uri.queryParameters['from-suggestion'] == 'true',
                  everySource:
                      state.uri.queryParameters['every-source'] == 'true',
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    GoRoute(
      path: '/manga/:mangaId',
      builder: (context, state) => Scaffold(
        appBar: AppBar(),
        body: Center(child: Text('MANGA ${state.pathParameters['mangaId']}')),
      ),
    ),
  ],
);

Future<void> _pumpSearch(
  WidgetTester tester, {
  required List<_SourceResult> sources,
  List<SourceDto> pinned = const [],
  bool everySource = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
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
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        globalSearchScopeProvider.overrideWith(
          pinned.isEmpty ? _AllScope.new : _SavedScope.new,
        ),
        sourceListProvider.overrideWith(
          (ref) async => [for (final s in sources) s.source],
        ),
        searchableSourcesProvider.overrideWith(
          (ref) => AsyncData([for (final s in sources) s.source]),
        ),
        pinnedSourcesProvider.overrideWithValue(pinned),
        for (final s in sources)
          sourceQuickSearchMangaListProvider(
            s.source.id,
            query: _query,
          ).overrideWith((ref) => s.search()),
      ],
      child: MaterialApp.router(
        routerConfig: _router(fromSuggestion: false, everySource: everySource),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('open search'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a failed source shows an inline error and Retry re-fetches '
      'only that source', (tester) async {
    final alpha = _source(id: '1', name: 'Alpha');
    final comix = _source(id: '2', name: 'Comix (EN)');
    final beta = _source(id: '3', name: 'Beta');
    var comixCalls = 0;
    var alphaCalls = 0;
    var betaCalls = 0;

    await _pumpSearch(
      tester,
      sources: [
        (
          source: alpha,
          search: () async {
            alphaCalls++;
            return <MangaDto>[];
          },
        ),
        (
          source: comix,
          search: () async {
            comixCalls++;
            if (comixCalls == 1) throw TimeoutException('timed out');
            return <MangaDto>[];
          },
        ),
        (
          source: beta,
          search: () async {
            betaCalls++;
            throw Exception('boom');
          },
        ),
      ],
    );

    expect(find.text("Couldn't reach Comix (EN)"), findsOneWidget);
    expect(find.text("Couldn't reach Beta"), findsOneWidget);
    expect(find.text("can't reach the server"), findsNothing);
    expect(alphaCalls, 1);

    final comixRow = find
        .ancestor(
          of: find.text("Couldn't reach Comix (EN)"),
          matching: find.byType(Row),
        )
        .first;
    await tester.tap(
      find.descendant(of: comixRow, matching: find.text('Retry')),
    );
    await tester.pumpAndSettle();

    expect(comixCalls, 2);
    expect(alphaCalls, 1);
    expect(betaCalls, 1);
    expect(find.text("Couldn't reach Comix (EN)"), findsNothing);
    expect(find.text("Couldn't reach Beta"), findsOneWidget);
  });

  testWidgets(
    'a results-only search explains an empty list and restores rows',
    (tester) async {
      await _pumpSearch(
        tester,
        sources: [
          (
            source: _source(id: '1', name: 'Alpha'),
            search: () async => <MangaDto>[],
          ),
        ],
      );

      expect(find.text('Alpha'), findsOneWidget);
      await tester.tap(find.text('Has results'));
      await tester.pumpAndSettle();
      expect(find.text('No search results'), findsOneWidget);
      expect(find.text('Alpha'), findsNothing);
      await tester.tap(find.text('All Sources'));
      await tester.pumpAndSettle();
      expect(find.text('Alpha'), findsOneWidget);
    },
  );

  testWidgets('on a narrow wide screen the field keeps a margin', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(669, 951)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Window buttons would follow the field on a computer.
    debugDesktopPlatformOverride = false;
    addTearDown(() => debugDesktopPlatformOverride = null);
    await _pumpSearch(tester, sources: const []);
    final field = tester.getRect(
      find.descendant(
        of: find.byType(DesktopTopBar),
        matching: find.byType(TextField),
      ),
    );
    expect(669 - field.right, inInclusiveRange(12, 24));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  for (final everySource in [true, false]) {
    testWidgets(
      everySource
          ? 'from Sources it starts with every source, not the pinned ones'
          : 'elsewhere it starts with the saved choice',
      (tester) async {
        final alpha = _source(id: '1', name: 'Alpha');
        final beta = _source(id: '2', name: 'Beta');
        final asked = <String>[];
        await _pumpSearch(
          tester,
          pinned: [alpha],
          everySource: everySource,
          sources: [
            for (final source in [alpha, beta])
              (
                source: source,
                search: () async {
                  asked.add(source.name);
                  return <MangaDto>[];
                },
              ),
          ],
        );
        expect(asked, everySource ? ['Alpha', 'Beta'] : ['Alpha']);
        expect(find.text('Alpha'), findsOneWidget);
        expect(find.text('Beta'), everySource ? findsOneWidget : findsNothing);
        // The saved choice is only the user's to change.
        final container = ProviderScope.containerOf(
          tester.element(find.byType(GlobalSearchScreen)),
        );
        expect(
          container.read(globalSearchScopeProvider),
          GlobalSearchSourceFilter.pinned,
        );

        await tester.tap(find.text(everySource ? 'Pinned sources' : 'All'));
        await tester.pumpAndSettle();
        expect(find.text('Beta'), everySource ? findsNothing : findsOneWidget);
        expect(
          container.read(globalSearchScopeProvider),
          everySource
              ? GlobalSearchSourceFilter.pinned
              : GlobalSearchSourceFilter.all,
        );
      },
    );
  }
}
