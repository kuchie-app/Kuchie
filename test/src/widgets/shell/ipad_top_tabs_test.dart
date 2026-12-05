import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/browse_center/presentation/extension/controller/extension_update_badge.dart';
import 'package:kuchie/src/features/offline/data/offline_nav_status.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/extensions/custom_extensions.dart';
import 'package:kuchie/src/widgets/desktop/desktop_top_bar.dart';
import 'package:kuchie/src/widgets/shell/big_screen_navigation_bar.dart';
import 'package:kuchie/src/widgets/shell/detail_navigation_shell_screen.dart';
import 'package:kuchie/src/widgets/shell/top_tabs.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pump(
  WidgetTester tester,
  Size size,
  Widget home, {
  int extensionUpdates = 0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(const {});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        downloadsPausedBadgeProvider.overrideWith((ref) => false),
        extensionUpdateBadgeCountProvider.overrideWith(
          (ref) async => extensionUpdates,
        ),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  const iPad = Size(820, 1180);
  const page = DetailNavigationShellScreen(child: Scaffold(body: Text('Page')));

  testWidgets('only an iPad has its tabs on top', (tester) async {
    bool? onTop;
    final probe = Builder(
      builder: (context) {
        onTop = context.usesTopTabBar;
        return const SizedBox();
      },
    );
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await _pump(tester, iPad, probe);
      expect(onTop, isTrue);
      // A phone on its side keeps its own tabs.
      await _pump(tester, const Size(932, 430), probe);
      expect(onTop, isFalse);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
    await _pump(tester, iPad, probe);
    expect(onTop, isFalse, reason: 'an Android tablet keeps the rail');
  });

  testWidgets('an iPad shows the tabs above the page, no sidebar', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await _pump(tester, iPad, page);
      expect(find.byType(WideTopTabs), findsOneWidget);
      expect(find.byType(BigScreenNavigationBar), findsNothing);
      final tabs = tester.getRect(find.byType(WideTopTabs));
      expect(
        tabs.bottom,
        lessThanOrEqualTo(tester.getTopLeft(find.text('Page')).dy),
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('an Android tablet keeps the sidebar', (tester) async {
    await _pump(tester, iPad, page);
    expect(find.byType(WideTopTabs), findsNothing);
    expect(find.byType(BigScreenNavigationBar), findsOneWidget);
  });

  testWidgets('a tab on top goes to its branch', (tester) async {
    final picked = <int>[];
    await _pump(
      tester,
      iPad,
      Scaffold(body: WideTopTabs(selectedBranch: 0, onSelected: picked.add)),
    );
    final l10n = AppLocalizations.of(tester.element(find.byType(WideTopTabs)))!;
    for (final (label, branch) in [
      (l10n.history, 2),
      (l10n.browse, 3),
      (l10n.more, 5),
    ]) {
      await tester.tap(find.text(label));
      expect(picked.last, branch, reason: label);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a badge sits after its label, not over it', (tester) async {
    await _pump(
      tester,
      iPad,
      Scaffold(body: WideTopTabs(selectedBranch: 0, onSelected: (_) {})),
      extensionUpdates: 3,
    );
    final l10n = AppLocalizations.of(tester.element(find.byType(WideTopTabs)))!;
    final label = tester.getRect(find.text(l10n.browse));
    final badge = tester.getRect(find.text('3'));
    expect(badge.left, greaterThanOrEqualTo(label.right));
  });

  group('the top bar back button', () {
    Widget bar() => Scaffold(
      body: SizedBox(
        height: 64,
        child: DesktopTitleSlot(
          leading: detailBackButton(() {}),
          title: const Text('Reader'),
        ),
      ),
    );

    testWidgets('is round with a chevron on an iPad', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await _pump(tester, iPad, bar());
        expect(find.byType(BackButton), findsNothing);
        expect(find.byIcon(Icons.arrow_back_ios_new_rounded), findsOneWidget);
        final button = find.descendant(
          of: find.byType(RoundBackButton),
          matching: find.byType(IconButton),
        );
        expect(tester.getSize(button), const Size.square(44));
        final title = tester.widget<RichText>(
          find.descendant(
            of: find.text('Reader'),
            matching: find.byType(RichText),
          ),
        );
        expect(title.text.style?.fontSize, 17);
        expect(title.text.style?.fontWeight, FontWeight.w600);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('stays the Material arrow on an Android tablet', (
      tester,
    ) async {
      await _pump(tester, iPad, bar());
      expect(find.byType(BackButton), findsOneWidget);
      expect(find.byType(RoundBackButton), findsNothing);
    });
  });
}
