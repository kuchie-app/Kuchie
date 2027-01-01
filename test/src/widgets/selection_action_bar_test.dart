import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_capability.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_toolbar.dart';
import 'package:kuchie/src/widgets/scroll_bottom_inset.dart';
import 'package:kuchie/src/widgets/selection_action_bar.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/native_toolbars.dart';

AppleGlassToolbarAction _action(String id, {VoidCallback? onPressed}) =>
    AppleGlassToolbarAction(
      id: id,
      symbol: 'heart',
      label: id,
      fallbackIcon: FluentIcons.heart_24_regular,
      onPressed: onPressed ?? () {},
    );

/// Forty rows; holding one picks it.
class _Page extends StatefulWidget {
  const _Page();

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  final picked = <int>{};

  void clear() => setState(picked.clear);

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SelectionBarHost(
      selecting: picked.isNotEmpty,
      onClear: clear,
      bar: picked.isEmpty
          ? null
          : SelectionActionBar(
              count: picked.length,
              onClear: clear,
              onSelectAll: () {},
              actions: [_action('Add')],
            ),
      child: Builder(
        builder: (context) => ListView.builder(
          padding: EdgeInsets.only(
            bottom: scrollBottomInset(context, extra: 0),
          ),
          itemCount: 40,
          itemExtent: 56,
          itemBuilder: (context, index) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onLongPress: () => setState(() => picked.add(index)),
            child: Text('Row $index'),
          ),
        ),
      ),
    ),
  );
}

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  required bool glass,
  Size size = const Size(402, 874),
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1
    ..padding = const FakeViewPadding(top: 62, bottom: 34)
    ..viewPadding = const FakeViewPadding(top: 62, bottom: 34);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      builder: (_, child) => AppleGlassScope(available: glass, child: child!),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final glass in [true, false]) {
    final look = glass ? 'glass' : 'material';

    testWidgets('$look: sits above the home indicator', (tester) async {
      await _pump(tester, const _Page(), glass: glass);
      await tester.longPress(find.text('Row 1'));
      await tester.pumpAndSettle();
      final bar = tester.getRect(find.byTooltip('Add'));
      expect(874 - bar.bottom, greaterThan(glass ? 20 : 34));
      expect(874 - bar.bottom, lessThan(64));
    });

    testWidgets('$look: the last row clears the bar', (tester) async {
      await _pump(tester, const _Page(), glass: glass);
      await tester.longPress(find.text('Row 1'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -4000));
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.text('Row 39')).bottom,
        lessThanOrEqualTo(tester.getRect(find.byTooltip('Add')).top),
      );
    });

    testWidgets('$look: rows stay put when the bar comes and goes', (
      tester,
    ) async {
      await _pump(tester, const _Page(), glass: glass);
      await tester.drag(find.byType(ListView), const Offset(0, -500));
      await tester.pumpAndSettle();
      final list = tester.state(find.byType(Scrollable).first);
      final row = find.text('Row 14');
      final before = tester.getTopLeft(row);
      await tester.longPress(row);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Add'), findsOneWidget);
      expect(tester.getTopLeft(row), before);
      await tester.tap(find.byTooltip('Clear selection'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Add'), findsNothing);
      expect(tester.getTopLeft(row), before);
      expect(tester.state(find.byType(Scrollable).first), same(list));
    });
  }

  testWidgets('Back ends the selection before it leaves the page', (
    tester,
  ) async {
    await _pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => const _Page())),
          child: const Text('Open'),
        ),
      ),
      glass: false,
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Row 2'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SelectionActionBar), findsNothing);
    expect(find.text('Row 2'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Row 2'), findsNothing);
  });

  testWidgets('the tab bar hides while a selection bar shows, and returns', (
    tester,
  ) async {
    await _pump(tester, const _Page(), glass: true);
    expect(selectionBarsShown.value, 0);
    await tester.longPress(find.text('Row 1'));
    await tester.pumpAndSettle();
    expect(selectionBarsShown.value, 1);
    await tester.tap(find.byTooltip('Clear selection'));
    await tester.pumpAndSettle();
    expect(selectionBarsShown.value, 0);
  });

  testWidgets('the bar comes up from below, and at once with Reduce Motion', (
    tester,
  ) async {
    await _pump(tester, const _Page(), glass: true);
    double top() => tester.getRect(find.byTooltip('Add')).top;
    await tester.longPress(find.text('Row 1'));
    await tester.pump();
    expect(top(), greaterThan(860), reason: 'below the screen');
    await tester.pump(const Duration(milliseconds: 240));
    final resting = top();
    expect(resting, lessThan(830));

    // Another row picked leaves it where it is.
    await tester.longPress(find.text('Row 3'));
    await tester.pump();
    expect(top(), resting);

    await tester.tap(find.byTooltip('Clear selection'));
    await tester.pumpAndSettle();
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Row 1'));
    await tester.pump();
    expect(top(), resting);
  });

  testWidgets('on iPhone it is one native capsule of plain icons', (
    tester,
  ) async {
    final toolbars = NativeToolbars(tester);
    await _pump(tester, const _Page(), glass: true);
    await tester.longPress(find.text('Row 1'));
    await tester.pumpAndSettle();
    final bar = toolbars.bars.values.single;
    expect(bar['joined'], isTrue);
    final actions = NativeToolbars.buttonsOf(bar);
    expect(actions.map((action) => action['id']), [
      'selection-clear',
      'selection-all',
      'Add',
    ]);
    // Only the close button has words: how many are picked.
    expect(actions.map((action) => action['title']), ['1', null, null]);
    expect(bar['quiet'], isTrue);
    // Room between the symbols: 8 more than a button, half of it at the start.
    expect(actions.map((action) => action['width']), [66, 56, 56]);
    expect(find.byType(FilledButton), findsNothing);
    expect(tester.takeException(), isNull);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets('many buttons and a long count fit the smallest phone', (
    tester,
  ) async {
    final toolbars = NativeToolbars(tester);
    await _pump(
      tester,
      Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: SelectionActionBar(
            count: 1280,
            onClear: () {},
            onSelectAll: () {},
            actions: [for (var i = 0; i < 5; i++) _action('Action $i')],
          ),
        ),
      ),
      glass: true,
      size: const Size(320, 568),
    );
    final widths = [
      for (final button in NativeToolbars.buttonsOf(
        toolbars.bars.values.single,
      ))
        button['width']! as double,
    ];
    expect(widths, hasLength(7));
    expect(
      widths.reduce((sum, width) => sum + width),
      lessThanOrEqualTo(320 - 2 * kAppleGlassBarInset + .01),
    );
    expect(tester.takeException(), isNull);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets('the symbols move closer before a button gets narrow', (
    tester,
  ) async {
    final toolbars = NativeToolbars(tester);
    Future<List<double>> widthsOf(int count) async {
      await _pump(
        tester,
        Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: SelectionActionBar(
              count: count,
              onClear: () {},
              onSelectAll: () {},
              actions: [for (var i = 0; i < 4; i++) _action('Action $i')],
            ),
          ),
        ),
        glass: true,
        size: const Size(375, 667),
      );
      await tester.pumpAndSettle();
      return [
        for (final button in NativeToolbars.buttonsOf(
          toolbars.bars.values.single,
        ))
          button['width']! as double,
      ];
    }

    expect(await widthsOf(1), [66, 56, 56, 56, 56, 56]);
    final many = await widthsOf(1280);
    // The whole count, and no button under its size.
    expect(many.first, greaterThanOrEqualTo(92));
    expect(many.last, inInclusiveRange(48, 55));
    expect(
      many.reduce((sum, width) => sum + width),
      closeTo(375 - 2 * kAppleGlassBarInset, .01),
    );
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets('a line parts the count from the buttons', (tester) async {
    await _pump(tester, const _Page(), glass: false);
    await tester.longPress(find.text('Row 1'));
    await tester.pumpAndSettle();
    final line = tester.getCenter(find.byType(VerticalDivider)).dx;
    expect(tester.getRect(find.text('1')).right, lessThan(line));
    final all = tester.getCenter(find.byTooltip('Select all')).dx;
    expect(all, greaterThan(line));
    expect(tester.getCenter(find.byTooltip('Add')).dx - all, 56);
  });

  testWidgets('a button with words is wide enough for them', (tester) async {
    final toolbars = NativeToolbars(tester);
    late BuildContext page;
    await _pump(
      tester,
      Builder(
        builder: (context) {
          page = context;
          return Center(
            child: AppleGlassToolbar(
              joined: true,
              actions: [
                for (final words in ['Move', 'Move these to another source'])
                  wordedGlassAction(
                    context,
                    id: words,
                    title: words,
                    label: '$words, 3 series',
                    onPressed: () {},
                  ),
                wordedGlassAction(
                  context,
                  id: 'remove',
                  symbol: 'trash',
                  icon: FluentIcons.delete_24_regular,
                  title: '14.4 MB',
                  label: 'Remove 14.4 MB',
                  color: Colors.red,
                  onPressed: null,
                ),
              ],
            ),
          );
        },
      ),
      glass: true,
    );
    expect(page.mounted, isTrue);
    final short = toolbars.button('Move');
    final long = toolbars.button('Move these to another source');
    // 17 points a letter in the test font, and the room at both ends.
    expect(short['width'], greaterThanOrEqualTo(4 * 17 + 28));
    expect(long['width'], greaterThanOrEqualTo(28 * 17 + 28));
    expect(short['symbol'], isEmpty);
    expect(short['label'], 'Move, 3 series');
    final remove = toolbars.button('remove');
    expect(remove['symbolLeading'], isTrue);
    expect(remove['width'], greaterThanOrEqualTo(7 * 17 + 58));
    expect(remove['enabled'], isFalse);
    expect(remove['color'], isNull, reason: 'greyed out, not red');
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets('without glass the buttons that do not fit scroll into view', (
    tester,
  ) async {
    var pressed = 0;
    await _pump(
      tester,
      Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: SelectionActionBar(
            count: 1280,
            onClear: () {},
            onSelectAll: () {},
            actions: [
              for (var i = 0; i < 5; i++) _action('Action $i'),
              _action('Last', onPressed: () => pressed++),
            ],
          ),
        ),
      ),
      glass: false,
      size: const Size(320, 568),
    );
    await tester.ensureVisible(find.byTooltip('Last'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Last'));
    expect(pressed, 1);
    expect(tester.getRect(find.byTooltip('Last')).right, lessThan(320));
  });
}
