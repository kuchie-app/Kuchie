import 'dart:convert';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/settings/presentation/customize_tabs/customize_tabs_screen.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_capability.dart';
import 'package:kuchie/src/widgets/ios/apple_symbol_icon.dart';
import 'package:kuchie/src/widgets/shell/nav_tabs_preference.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'Customize tabs opened from a page of a nested navigator goes back to it',
    (tester) async {
      SharedPreferences.setMockInitialValues(const {});
      final prefs = await SharedPreferences.getInstance();
      // Server mode: General is a page of the settings shell, which has its
      // own navigator inside the app's.
      final shell = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Navigator(
              key: shell,
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () => openCustomizeTabs(context),
                    child: const Text('General'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('General'));
      await tester.pumpAndSettle();
      expect(find.byType(CustomizeTabsScreen), findsOneWidget);
      expect(
        shell.currentState!.canPop(),
        isFalse,
        reason: 'the page goes over the shell, not inside it',
      );

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(CustomizeTabsScreen), findsNothing);
      expect(find.text('General'), findsOneWidget);
    },
  );

  testWidgets('the page stays in place when Labels is switched', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(const {});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CustomizeTabsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The preview of the bar holds the page's first row.
    final bar = find
        .ancestor(
          of: find.text('Library').first,
          matching: find.byType(Container),
        )
        .first;
    List<Rect> places() => [
      tester.getRect(bar),
      for (final found in [find.byType(Switch), find.byType(ListTile)])
        for (var i = 0; i < found.evaluate().length; i++)
          tester.getRect(found.at(i)),
    ];
    final before = places();
    expect(before.length, greaterThan(7));
    final icons = find.descendant(
      of: bar,
      matching: find.byIcon(AppTab.library.data.icon),
    );
    expect(tester.getCenter(icons).dy, lessThan(before.first.center.dy));

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(places(), before);
    // Without its label the icon is in the middle, as in the bar itself.
    expect(tester.getCenter(icons.last).dy, before.first.center.dy);
  }, variant: TargetPlatformVariant.mobile());

  group('the preview has the icons of the bar itself', () {
    const channel = MethodChannel('kuchie/apple_liquid_glass');
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA'
      '60e6kgAAAABJRU5ErkJggg==',
    );

    Future<List<String>> open(
      WidgetTester tester, {
      required bool glass,
      bool known = true,
    }) async {
      final asked = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method != 'symbolImage') return null;
        asked.add((call.arguments as Map)['name'] as String);
        return known ? png : null;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      PaintingBinding.instance.imageCache.clear();
      tester.view
        ..physicalSize = const Size(402, 874)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues(const {});
      final prefs = await SharedPreferences.getInstance();
      await tester.runAsync(() async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
            child: MaterialApp(
              builder: (_, child) =>
                  AppleGlassScope(available: glass, child: child!),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const CustomizeTabsScreen(),
            ),
          ),
        );
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
      return asked;
    }

    final newspaper = find.byIcon(AppTab.updates.data.icon);

    testWidgets('Liquid Glass', (tester) async {
      final asked = await open(tester, glass: true);
      expect(asked, [
        'books.vertical.fill',
        'bolt.fill',
        'safari',
        'clock.fill',
        'gearshape.fill',
      ]);
      expect(newspaper, findsNothing);
      expect(find.byType(RawImage), findsNWidgets(5));
      // As high as the icons of other devices.
      expect(tester.getSize(find.byType(AppleSymbolIcon).first).height, 22);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('with every tab on, names get smaller instead of cut', (
      tester,
    ) async {
      await open(tester, glass: true);
      tester.view.physicalSize = const Size(440, 956);
      await tester.tap(find.text('Downloads').last);
      await tester.pumpAndSettle();
      final icons = find.byType(AppleSymbolIcon);
      expect(icons, findsNWidgets(AppTab.values.length));
      // The test's letters are wide: the longest name has no room for them.
      for (final name in ['Library', 'Updates', 'History']) {
        final label = tester.renderObject<RenderParagraph>(
          find.text(name).first,
        );
        expect(label.didExceedMaxLines, isFalse, reason: name);
      }
      expect({
        for (var i = 0; i < AppTab.values.length; i++)
          tester.getCenter(icons.at(i)).dy,
      }, hasLength(1));
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('an icon the system lacks', (tester) async {
      await open(tester, glass: true, known: false);
      expect(newspaper, findsOneWidget);
      expect(tester.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('without Liquid Glass', (tester) async {
      expect(await open(tester, glass: false), isEmpty);
      expect(newspaper, findsOneWidget);
    }, variant: TargetPlatformVariant.mobile());
  });
}
