import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kuchie/src/features/settings/presentation/more/more_split_view.dart';
import 'package:kuchie/src/features/settings/widgets/settings_group_card/settings_group_card.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// More on a wide screen: the list on the left, a row's page on the right,
/// the row marked, and a page's own pages stacked in the right side.
void main() {
  Widget page(String name) => Builder(
    builder: (context) => Scaffold(
      body: Column(
        children: [
          Text('$name page'),
          TextButton(
            onPressed: () => const _Sub().push<void>(context),
            child: const Text('open route'),
          ),
          TextButton(
            onPressed: () => MoreSplitScope.navigatorFor(context)!.push(
              MaterialPageRoute<void>(
                builder: (_) => const Scaffold(body: Text('deeper')),
              ),
            ),
            child: const Text('open deeper'),
          ),
        ],
      ),
    ),
  );

  Widget list() => Builder(
    builder: (context) => ListView(
      children: [
        for (final name in ['General', 'Library'])
          SettingsGroupRow(
            key: ValueKey(name),
            title: name,
            selected: MoreSplitScope.selected(context, name),
            onTap: () =>
                openMorePage(context, name, page: page(name), otherwise: () {}),
          ),
      ],
    ),
  );

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.iOS),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: MoreSplitView(list: list())),
      ),
    );
    await tester.pumpAndSettle();
  }

  bool selected(WidgetTester tester, String name) => tester
      .widget<ListTile>(
        find.descendant(
          of: find.byKey(ValueKey(name)),
          matching: find.byType(ListTile),
        ),
      )
      .selected;

  testWidgets('a row opens its page beside the list, and is marked', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Choose a setting on the left'), findsOneWidget);

    await tester.tap(find.text('General'));
    await tester.pumpAndSettle();
    expect(find.text('General page'), findsOneWidget);
    expect(find.text('Library'), findsOneWidget, reason: 'the list stays');
    expect(selected(tester, 'General'), isTrue);
    // Beside the list, not over it.
    expect(
      tester.getTopLeft(find.text('General page')).dx,
      greaterThan(tester.getTopRight(find.byKey(const ValueKey('General'))).dx),
    );

    // Another row replaces it: no stack of rows behind.
    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();
    expect(find.text('Library page'), findsOneWidget);
    expect(find.text('General page'), findsNothing);
    expect(selected(tester, 'Library'), isTrue);
    expect(selected(tester, 'General'), isFalse);
  });

  testWidgets("a page's own page goes on top, on the right", (tester) async {
    await pump(tester);
    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('open deeper'));
    await tester.pumpAndSettle();
    expect(find.text('deeper'), findsOneWidget);
    expect(find.text('General'), findsOneWidget, reason: 'the list stays');

    // A row from the list clears the deeper page too.
    await tester.tap(find.text('General'));
    await tester.pumpAndSettle();
    expect(find.text('deeper'), findsNothing);
    expect(find.text('General page'), findsOneWidget);
  });

  testWidgets("a settings route from a page opens on the right, with back", (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();
    expect(find.byType(BackButton), findsNothing, reason: 'the list is back');
    await tester.tap(find.text('open route'));
    await tester.pumpAndSettle();
    expect(find.text('sub page'), findsOneWidget);
    expect(find.text('General'), findsOneWidget, reason: 'the list stays');
    expect(find.byType(BackButton), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Library page'), findsOneWidget);
    expect(selected(tester, 'Library'), isTrue);
  });
}

/// A settings route: outside the split it would go through GoRouter.
class _Sub extends GoRouteData with MorePaneRoute {
  const _Sub();

  @override
  Widget get morePaneScreen =>
      Scaffold(appBar: AppBar(), body: const Text('sub page'));
}
