import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/browse_center/domain/source/source_model.dart';
import 'package:kuchie/src/routes/router_config.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_capability.dart';
import 'package:kuchie/src/widgets/ios/collapsing_title_scaffold.dart';
import 'package:kuchie/src/widgets/ios/scroll_edge_blur.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('a search field under the title spans the page like the tabs', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: CollapsingTitleScaffold(
          title: 'Local source',
          below: const SizedBox(key: Key('search'), height: 44),
          pinned: const PreferredSize(
            preferredSize: Size.fromHeight(48),
            child: SizedBox.shrink(),
          ),
          actions: const [],
          body: ListView(children: const [SizedBox(height: 2000)]),
        ),
      ),
    );
    await tester.pump();
    final field = tester.getRect(find.byKey(const Key('search')));
    expect(field.left, 16);
    expect(field.width, 402 - 32, reason: 'not a short field in the middle');
  });

  testWidgets('the blur under the bar fades out instead of a hard edge', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: AppleGlassScope(
          available: true,
          child: CollapsingTitleScaffold(
            title: 'Local source',
            pinned: const PreferredSize(
              preferredSize: Size.fromHeight(48),
              child: SizedBox(key: Key('pinned'), height: 48),
            ),
            actions: const [],
            body: ListView(
              controller: scroll,
              children: const [SizedBox(height: 4000)],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(BackdropFilter), findsNothing, reason: 'at rest');

    scroll.jumpTo(600);
    await tester.pump();

    final filters = find.byType(BackdropFilter);
    expect(filters, findsNWidgets(ScrollEdgeBlur.bands + 1));
    double sigma(Element e) => double.parse(
      RegExp(
        r'blur\(([\d.]+)',
      ).firstMatch((e.widget as BackdropFilter).filter.toString())!.group(1)!,
    );
    final sigmas = filters.evaluate().map(sigma).toList();
    for (var i = 1; i < sigmas.length; i++) {
      expect(sigmas[i], lessThan(sigmas[i - 1]));
    }
    final pinned = tester.getRect(find.byKey(const Key('pinned')));
    expect(
      tester.getRect(filters.last).bottom,
      pinned.center.dy,
      reason: 'gone by the middle of the filters',
    );
    expect(tester.getRect(filters.first).bottom, pinned.center.dy - 56);
  });

  test('a kept search travels with popular and latest', () {
    const route = SourceTypeRoute(
      sourceId: '1',
      sourceType: SourceType.LATEST,
      search: 'one piece',
    );
    expect(Uri.parse(route.location).queryParameters['search'], 'one piece');
    expect(
      Uri.parse(
        const SourceTypeRoute(
          sourceId: '1',
          sourceType: SourceType.POPULAR,
        ).location,
      ).queryParameters,
      isEmpty,
      reason: 'clearing the search drops it from the page',
    );
  });
}
