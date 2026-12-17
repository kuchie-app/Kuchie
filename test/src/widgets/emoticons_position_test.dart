import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/widgets/emoticons.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_capability.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_floating_header.dart';
import 'package:kuchie/src/widgets/kuchie_face.dart';
import 'package:material_ui/material_ui.dart';

/// Empty pages showed the face at different heights: some give Emoticons the
/// whole page, some only the room below their header, and a button under the
/// title pushed a centred face up.
void main() {
  const screen = Size(402, 874);
  const bar = 80.0;

  Future<double> faceOn(WidgetTester tester, Widget page) async {
    tester.view
      ..physicalSize = screen * 3
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: AppleGlassDockScope(
          height: bar,
          child: Scaffold(body: page),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    return tester.getCenter(find.byType(KuchieFace)).dy;
  }

  Widget belowHeader(double header, Widget empty) => AppleGlassFloatingHeader(
    inset: header,
    child: CustomScrollView(
      slivers: [
        SliverToBoxAdapter(child: SizedBox(height: header)),
        SliverFillRemaining(child: empty),
      ],
    ),
  );

  testWidgets('every empty page shows the face at the same height', (
    tester,
  ) async {
    // Sources and Library: the whole page, with buttons.
    final whole = await faceOn(
      tester,
      AppleGlassFloatingHeader(
        inset: 165,
        child: Emoticons(
          title: 'No sources found',
          button: FilledButton(onPressed: () {}, child: const Text('Add')),
        ),
      ),
    );
    // Extensions: below the Browse header.
    final extensions = await faceOn(
      tester,
      belowHeader(
        165,
        Emoticons(
          title: 'No extensions found',
          button: FilledButton(onPressed: () {}, child: const Text('Stores')),
        ),
      ),
    );
    // Updates: below a shorter header and a line of its own.
    final updates = await faceOn(
      tester,
      belowHeader(
        150,
        Emoticons(
          title: 'No updates found',
          button: TextButton(onPressed: () {}, child: const Text('Refresh')),
        ),
      ),
    );
    // History: the whole page, a title only.
    final history = await faceOn(
      tester,
      const AppleGlassFloatingHeader(
        inset: 115,
        child: Emoticons(title: 'No reading history found'),
      ),
    );

    // The middle of the page above the tab bar; the face's own 8 below it
    // belongs to the face's box.
    final middle = (screen.height - bar) / 2 - 4;
    expect(whole, closeTo(middle, 0.5));
    expect(extensions, closeTo(middle, 0.5));
    expect(updates, closeTo(middle, 0.5));
    expect(history, closeTo(middle, 0.5));
  });

  testWidgets('without glass, a header above the page does not move the face', (
    tester,
  ) async {
    // An iPad without Liquid Glass: tabs on top, and each tab's header sits
    // above its page instead of floating over it. Browse's header is taller.
    const ipad = Size(768, 1024);
    const topTabs = 80.0;
    Future<double> tabWithHeader(double header) async {
      tester.view
        ..physicalSize = ipad * 2
        ..devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                const SizedBox(height: topTabs),
                Expanded(
                  child: EmoticonsPageArea(
                    child: Column(
                      children: [
                        SizedBox(height: header),
                        Expanded(
                          child: Navigator(
                            key: ValueKey(header),
                            onGenerateRoute: (_) => MaterialPageRoute<void>(
                              builder: (_) => Emoticons(
                                title: 'No sources found',
                                button: FilledButton(
                                  onPressed: () {},
                                  child: const Text('Extensions'),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      return tester.getCenter(find.byType(KuchieFace)).dy;
    }

    final library = await tabWithHeader(60);
    final browse = await tabWithHeader(120);
    final middle = topTabs + (ipad.height - topTabs) / 2 - 4;
    expect(library, closeTo(middle, 0.5));
    expect(browse, closeTo(middle, 0.5));
  });

  testWidgets('a button under the moved face still takes taps', (tester) async {
    var tapped = 0;
    await faceOn(
      tester,
      belowHeader(
        165,
        Emoticons(
          title: 'No extensions found',
          button: FilledButton(
            onPressed: () => tapped++,
            child: const Text('Stores'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Stores'));
    expect(tapped, 1);
  });

  testWidgets('a box away from the middle centres in itself', (tester) async {
    final face = await faceOn(
      tester,
      const Column(
        children: [
          SizedBox(height: 200, child: Emoticons(title: 'Empty section')),
          Spacer(),
        ],
      ),
    );
    final title = tester.getRect(find.text('Empty section'));
    final faceTop = tester.getRect(find.byType(KuchieFace)).top;
    expect(face, lessThan(200));
    // As much room above the face as below the title.
    expect(faceTop, closeTo(200 - title.bottom, 1));
  });

  testWidgets('the face stays clear of a tall header', (tester) async {
    tester.view
      ..physicalSize = const Size(874, 402) * 3
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppleGlassFloatingHeader(
            inset: 220,
            child: Emoticons(
              title: 'No sources found',
              button: FilledButton(onPressed: () {}, child: const Text('Add')),
            ),
          ),
        ),
      ),
    );
    // The middle of the page (about 190) is under the header here.
    expect(
      tester.getRect(find.byType(KuchieFace)).top,
      greaterThanOrEqualTo(220),
    );
    expect(find.text('Add').hitTestable(), findsOneWidget);
  });
}
