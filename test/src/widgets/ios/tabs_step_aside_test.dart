import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_capability.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_segments.dart';
import 'package:kuchie/src/widgets/ios/scroll_edge_blur.dart';
import 'package:kuchie/src/widgets/ios/scroll_under_scaffold.dart';
import 'package:kuchie/src/widgets/shell/tab_bar_shrink.dart';
import 'package:material_ui/material_ui.dart';

/// The row of tabs under a page's title steps aside with the tab bar.
void main() {
  late List<Object?> sent;
  late int made;
  late ValueNotifier<bool> small;

  void listen(WidgetTester tester) {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
      call,
    ) async {
      if (call.method != 'create') return null;
      made++;
      final arguments = call.arguments as Map;
      final channel = MethodChannel(
        '${arguments['viewType']}/${arguments['id']}',
      );
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'away') sent.add(call.arguments);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        SystemChannels.platform_views,
        null,
      ),
    );
  }

  setUp(() {
    sent = [];
    made = 0;
    small = ValueNotifier(false);
  });

  var tapped = -1;
  Widget page({bool steps = true, bool floats = true}) {
    final screen = Builder(
      builder: (context) {
        final away = steps ? TabBarShrink.of(context) : null;
        return ScrollUnderScaffold(
          appBar: AppBar(title: const Text('Browse')),
          header: AppleGlassSegments(
            labels: const ['Sources', 'Extensions'],
            selectedIndex: 0,
            onSelected: (_) {},
            away: away,
            fallback: const PreferredSize(
              preferredSize: Size.fromHeight(48),
              child: SizedBox.shrink(),
            ),
          ),
          headerAway: away,
          body: ListView.builder(
            itemExtent: 60,
            itemCount: 60,
            itemBuilder: (context, index) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => tapped = index,
              child: Text('Row $index'),
            ),
          ),
        );
      },
    );
    return MaterialApp(
      builder: (_, child) => AppleGlassScope(available: true, child: child!),
      home: floats
          ? TabBarShrink(
              small: small,
              enabled: true,
              page: '/browse',
              child: screen,
            )
          : screen,
    );
  }

  Future<void> drag(WidgetTester tester, double dy) async {
    final finger = await tester.startGesture(const Offset(195, 500));
    for (var i = 0; i < 20; i++) {
      await finger.moveBy(Offset(0, dy / 20));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(milliseconds: 200));
    await finger.up();
    await tester.pumpAndSettle();
  }

  testWidgets('goes as a list scrolls on, comes back as one turns back', (
    tester,
  ) async {
    listen(tester);
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    final bar = tester.getBottomLeft(find.byType(AppBar)).dy;
    final tabs = tester.getRect(find.byType(UiKitView));

    await drag(tester, -300);
    expect(small.value, isTrue);
    expect(sent, [true]);
    // Its room stays, so no list moves; the blur ends with the title.
    expect(tester.getRect(find.byType(UiKitView)), tabs);
    final short = tester.getBottomLeft(find.byType(ScrollEdgeBlur)).dy;
    expect(short, lessThanOrEqualTo(bar + 8));

    // A touch there reaches the list.
    tapped = -1;
    await tester.tapAt(tabs.center);
    await tester.pump();
    expect(tapped, isNonNegative);

    await drag(tester, 60);
    expect(sent, [true, false]);
    expect(
      tester.getBottomLeft(find.byType(ScrollEdgeBlur)).dy,
      greaterThan(short),
    );
    expect(made, 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('comes back for a search, as the same native view', (
    tester,
  ) async {
    listen(tester);
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    await drag(tester, -300);
    expect(sent, [true]);
    await tester.pumpWidget(page(steps: false));
    await tester.pumpAndSettle();
    expect(sent, [true, false]);
    await drag(tester, -300);
    expect(sent, [true, false]);
    expect(made, 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('stays where the tab bar does not float', (tester) async {
    listen(tester);
    await tester.pumpWidget(page(floats: false));
    await tester.pumpAndSettle();
    await drag(tester, -300);
    expect(sent, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
