// Browse's three lists with as much in them as a user could have: 800
// sources (60 pinned), 1,500 extensions, 300 sources to migrate from.

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/db_keys.dart';
import 'package:kuchie/src/features/browse_center/data/extension_repository/extension_repository.dart';
import 'package:kuchie/src/features/browse_center/domain/extension/extension_model.dart';
import 'package:kuchie/src/features/browse_center/domain/source/source_model.dart';
import 'package:kuchie/src/features/browse_center/presentation/extension/controller/extension_controller.dart';
import 'package:kuchie/src/features/browse_center/presentation/extension/extension_screen.dart';
import 'package:kuchie/src/features/browse_center/presentation/extension/widgets/extension_list_tile.dart';
import 'package:kuchie/src/features/browse_center/presentation/source/controller/source_controller.dart';
import 'package:kuchie/src/features/browse_center/presentation/source/source_screen.dart';
import 'package:kuchie/src/features/browse_center/presentation/source/widgets/pinned_sources_order.dart';
import 'package:kuchie/src/features/browse_center/presentation/source/widgets/source_list_tile.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_manga_list.dart';
import 'package:kuchie/src/features/migration/controller/bulk_migration_providers.dart';
import 'package:kuchie/src/features/migration/domain/library_source_groups.dart';
import 'package:kuchie/src/features/migration/presentation/screens/migration_source_picker_screen.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/graphql/__generated__/schema.graphql.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/fast_scroller.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_capability.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_floating_header.dart';
import 'package:kuchie/src/widgets/kuchie_character_motion.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../../helpers/device_screens.dart';
import '../../../../../helpers/fake_extension_repository.dart';

const _languages = ['all', 'en', 'id', 'ja', 'ko', 'zh', 'es', 'fr'];

SourceDto _source(
  int id, {
  bool pinned = false,
  bool latest = true,
  String? name,
}) => SourceDto.fromJson({
  'displayName': name ?? 'Source ${'$id'.padLeft(3, '0')}',
  'iconUrl': '',
  'id': '$id',
  'isConfigurable': false,
  'contentWarning': 'SAFE',
  'lang': _languages[id % _languages.length],
  'name': name ?? 'Source ${'$id'.padLeft(3, '0')}',
  'supportsLatest': latest,
  '__typename': 'SourceType',
  'meta': [
    if (pinned)
      {
        'key': 'webUI_isPinned',
        'value': 'true',
        '__typename': 'SourceMetaType',
      },
  ],
  'extension': {
    'pkgName': 'pkg',
    'repo': 'repo',
    'isObsolete': false,
    '__typename': 'ExtensionType',
  },
});

Extension _extension(int id) => Extension(
  pkgName: 'org.example.$id',
  name: 'Extension $id',
  lang: _languages[id % _languages.length],
  versionName: '1.4.$id',
  versionCodeLong: '2',
  contentWarning: id.isEven
      ? Enum$ContentWarning.SAFE
      : Enum$ContentWarning.MIXED,
  hasUpdate: false,
  iconUrl: '',
  isInstalled: false,
  isObsolete: false,
);

void main() {
  const header = 165.0;
  const tabBar = 83.0;
  late ProviderContainer container;
  late SharedPreferences prefs;

  Future<void> open(
    WidgetTester tester,
    Widget tab, {
    int pinned = 60,
    Size size = const Size(390, 844),
    double textScale = 1,
    double keyboard = 0,
    Locale locale = const Locale('en'),
    Map<String, Object> settings = const {},
    String? search,
    bool latest = true,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1
      ..viewInsets = FakeViewPadding(bottom: keyboard);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      DBKeys.sourceLanguageFilter.name: ['lastUsed', ..._languages],
      DBKeys.extensionLanguageFilter.name: ['installed', ..._languages],
      DBKeys.sourceLastUsed.name: '5',
      ...settings,
    });
    prefs = await SharedPreferences.getInstance();
    final sources = [
      for (var id = 1; id <= 800; id++)
        _source(id, pinned: id <= pinned, latest: latest),
    ];
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        sourceListProvider.overrideWith((ref) async => sources),
        extensionRepositoryProvider.overrideWithValue(
          FakeExtensionRepository(),
        ),
        extensionProvider.overrideWith(
          (ref) async => [for (var id = 0; id < 1500; id++) _extension(id)],
        ),
        libraryMangaListProvider.overrideWith((ref) async => []),
        librarySourceGroupsProvider.overrideWith(
          (ref) async => [
            for (var id = 0; id < 300; id++)
              LibrarySourceGroup(
                sourceId: '$id',
                displayName: 'Source $id',
                count: 300 - id,
                isObsolete: id % 9 == 4,
              ),
          ],
        ),
      ],
    );
    addTearDown(container.dispose);
    if (search != null) {
      for (final query in [
        sourceSearchQueryProvider,
        extensionQueryProvider,
        migrationSourcePickerQueryProvider,
      ]) {
        container.listen(query, (_, _) {});
      }
      container.read(sourceSearchQueryProvider.notifier).update(search);
      container.read(extensionQueryProvider.notifier).update(search);
      container
          .read(migrationSourcePickerQueryProvider.notifier)
          .update(search);
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          key: UniqueKey(),
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: AppleGlassDockScope(
            height: tabBar,
            child: Scaffold(
              body: AppleGlassFloatingHeader(inset: header, child: tab),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  double top(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text).first).dy;

  group('Sources', () {
    testWidgets('last used stands above the pinned ones', (tester) async {
      await open(tester, const SourceScreen(), pinned: 3);
      expect(top(tester, 'Last used'), lessThan(top(tester, 'Pinned')));
      expect(top(tester, 'Pinned'), lessThan(top(tester, 'Multi')));
      expect(find.text('All'), findsNothing);
    });

    testWidgets('pinned ones are dragged into another order, kept and used '
        'everywhere', (tester) async {
      // Wide enough for names on one line.
      await open(tester, const SourceScreen(), size: const Size(590, 844));
      List<String> order() => [
        for (final source in container.read(pinnedSourcesProvider))
          source.name.substring(7),
      ];
      expect(order().take(3), ['001', '002', '003']);

      // In the list itself: no row moves when the handles come.
      final places = [
        for (final name in ['Pinned', 'Source 001', 'Source 004'])
          top(tester, name),
      ];
      await tester.tap(find.byTooltip('Reorder'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect([
        for (final name in ['Pinned', 'Source 001', 'Source 004'])
          top(tester, name),
      ], places);
      final handles = find.byType(ReorderableDragStartListener);
      // Of sixty pins, those that show.
      expect(handles.evaluate().length, lessThan(25));

      final first = tester.getCenter(handles.at(0));
      final third = tester.getCenter(handles.at(2));
      final drag = await tester.startGesture(first);
      await tester.pump(const Duration(milliseconds: 20));
      // As a finger does it: bit by bit, a little past the third row.
      for (var dy = first.dy; dy < third.dy + 30; dy += 12) {
        await drag.moveTo(Offset(first.dx, dy));
        await tester.pump(const Duration(milliseconds: 30));
      }
      await tester.pump(const Duration(milliseconds: 300));
      await drag.up();
      await tester.pumpAndSettle();

      expect(order().take(4), ['002', '003', '001', '004']);
      // All sixty keep their place the next time too.
      expect(prefs.getStringList(DBKeys.sourcePinnedOrder.name)!.take(4), [
        '2',
        '3',
        '1',
        '4',
      ]);
      expect(prefs.getStringList(DBKeys.sourcePinnedOrder.name), hasLength(60));
      // Search everywhere asks them in this order as well.
      final search = container.listen(searchableSourcesProvider, (_, _) {});
      expect(search.read().value!.first.name, 'Source 002');

      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(handles, findsNothing);
      expect(find.byTooltip('Reorder'), findsOneWidget);
      expect(
        tester
            .widgetList<SourceListTile>(find.byType(SourceListTile))
            // The last used one comes first.
            .skip(1)
            .take(3)
            .map((tile) => tile.source.name),
        ['Source 002', 'Source 003', 'Source 001'],
      );
    });

    testWidgets('no button for a single pin, or while searching', (
      tester,
    ) async {
      await open(tester, const SourceScreen(), pinned: 1);
      expect(find.text('Pinned'), findsOneWidget);
      expect(find.byTooltip('Reorder'), findsNothing);
      await open(tester, const SourceScreen(), search: 'Source 01');
      expect(find.text('Pinned'), findsOneWidget);
      expect(find.byTooltip('Reorder'), findsNothing);
    });

    testWidgets('a row being put in order opens nothing, a search ends it', (
      tester,
    ) async {
      await open(tester, const SourceScreen(), pinned: 4);
      await tester.tap(find.byTooltip('Reorder'));
      await tester.pumpAndSettle();
      // Would ask for a router, and there is none here.
      await tester.tap(find.text('Source 002'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final search = container.read(sourceSearchQueryProvider.notifier);
      container.listen(sourceSearchQueryProvider, (_, _) {});
      search.update('Source 00');
      await tester.pumpAndSettle();
      expect(find.text('Done'), findsNothing);
      search.update('');
      await tester.pumpAndSettle();
      expect(find.byType(ReorderableDragStartListener), findsNothing);
      expect(find.byTooltip('Reorder'), findsOneWidget);
    });

    testWidgets('fits every screen and text size while put in order', (
      tester,
    ) async {
      for (final MapEntry(key: device, value: size) in deviceScreens.entries) {
        for (final scale in const [1.0, largestText]) {
          await open(
            tester,
            const SourceScreen(),
            size: size,
            textScale: scale,
            pinned: 6,
            // The word Latest alone is wider than a small screen at ×3.1.
            latest: false,
            settings: {DBKeys.sourceLastUsed.name: 'none'},
          );
          await tester.tap(find.byTooltip('Reorder'));
          await tester.pumpAndSettle();
          final reason = '$device ×$scale';
          // Below the fold on the smallest, with its heading above.
          final rows = find.byType(PinnedSourcesOrder, skipOffstage: false);
          expect(tester.takeException(), isNull, reason: reason);
          expect(rows, findsOneWidget, reason: reason);
          await tester.tap(find.text('Done'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: reason);
          expect(rows, findsNothing, reason: reason);
        }
      }
    });
  });

  test('pinned later, a source goes behind those already arranged', () {
    final sources = [
      for (final (id, name) in [(1, 'A'), (2, 'B'), (3, 'C'), (4, 'D')])
        _source(id, pinned: true, name: name),
    ];
    String names(List<String> order) =>
        pinnedSourcesFrom(sources, order).map((source) => source.name).join();
    expect(names(const []), 'ABCD');
    expect(names(const ['3', '1']), 'CABD');
    // Sources gone since are passed over.
    expect(names(const ['99', '4', '98', '2']), 'DBAC');
  });

  test('one order for the server and this iPhone', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(
          await SharedPreferences.getInstance(),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(sourcePinnedOrderProvider, (_, _) {});
    final order = container.read(sourcePinnedOrderProvider.notifier);
    order.arrange(['3', '1', '2']);
    // In Local mode only two of them are pinned.
    order.arrange(['pkg.b:2', 'pkg.c:3']);
    expect(container.read(sourcePinnedOrderProvider), ['2', '3', '1']);
  });

  group('the scroll handle', () {
    for (final (name, tab, row) in [
      ('Sources', const SourceScreen(), find.byType(SourceListTile)),
      ('Extensions', const ExtensionScreen(), find.byType(ExtensionListTile)),
      ('Migrate', const MigrationSourcePickerBody(), find.byType(ListTile)),
    ]) {
      testWidgets('takes $name to its end and back', (tester) async {
        await open(tester, tab);
        final thumb = find.byKey(FastScroller.thumbKey);
        expect(thumb.hitTestable(), findsNothing);
        await tester.drag(row.at(1), const Offset(0, -250));
        await tester.pump(const Duration(milliseconds: 200));
        // Below the header that floats over the list.
        expect(tester.getTopLeft(thumb).dy, greaterThanOrEqualTo(header));

        final position = tester
            .state<ScrollableState>(
              find
                  .descendant(
                    of: find.byType(CustomScrollView),
                    matching: find.byType(Scrollable),
                  )
                  .first,
            )
            .position;
        final hold = await tester.startGesture(tester.getCenter(thumb));
        for (var i = 0; i < 16; i++) {
          await hold.moveBy(const Offset(0, 50));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(position.extentAfter, lessThan(1));
        expect(position.pixels, greaterThan(15000));
        for (var i = 0; i < 16; i++) {
          await hold.moveBy(const Offset(0, -50));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await hold.up();
        await tester.pumpAndSettle(const Duration(seconds: 2));
        expect(tester.takeException(), isNull);
        expect(position.pixels, 0);
      });
    }
  });

  group('nothing found', () {
    const tabs = <String, Widget>{
      'Sources': SourceScreen(),
      'Extensions': ExtensionScreen(),
      'Migrate': MigrationSourcePickerBody(hideInnerSearchOnDesktop: true),
    };
    for (final (place, keyboard) in [
      ('', 0.0),
      (' above the keyboard', 336.0),
    ]) {
      testWidgets('is said at the same height in every tab$place', (
        tester,
      ) async {
        final places = <String, (Offset, Offset, Offset)>{};
        for (final MapEntry(key: name, value: tab) in tabs.entries) {
          await open(tester, tab, search: 'zzzz', keyboard: keyboard);
          final l10n = lookupAppLocalizations(const Locale('en'));
          places[name] = (
            tester.getCenter(find.byType(KuchieCharacterMotion)),
            tester.getCenter(find.text(l10n.noSearchResults)),
            tester.getCenter(find.text(l10n.tryDifferentSearchTerm)),
          );
          final message = tester.getRect(
            find.text(l10n.tryDifferentSearchTerm),
          );
          expect(message.bottom, lessThan(844 - keyboard));
          expect(
            tester.getRect(find.byType(KuchieCharacterMotion)).top,
            greaterThanOrEqualTo(header),
          );
        }
        expect(places['Extensions'], places['Sources']);
        expect(places['Migrate'], places['Sources']);
      });
    }
  });
}
