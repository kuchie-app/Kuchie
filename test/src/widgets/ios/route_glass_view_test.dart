import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/widgets/ios/route_glass_view.dart';
import 'package:material_ui/material_ui.dart';

const _below = Key('below');
const _above = Key('above');

bool _sliding(WidgetTester tester, Key key) => tester
    .state<RouteGlassViewState>(find.byKey(key, skipOffstage: false))
    .sliding;

Route<void> _page(Widget child) =>
    MaterialPageRoute<void>(builder: (_) => Scaffold(body: child));

const _glass = SizedBox(width: 40, height: 40);

void main() {
  testWidgets('marks its page only while that page slides', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: const RouteGlassView(key: _below, child: _glass),
      ),
    );
    expect(_sliding(tester, _below), isFalse);

    navigator.currentState!.push(
      _page(
        const Center(
          child: RouteGlassView(key: _above, child: _glass),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(_sliding(tester, _above), isTrue);
    expect(_sliding(tester, _below), isFalse);
    // The mark is as large as the page, whatever the size of the view.
    expect(
      tester.renderObject(find.byKey(_above)),
      paints..rect(rect: const Rect.fromLTWH(-380, -280, 800, 600)),
    );
    await tester.pumpAndSettle();
    expect(_sliding(tester, _above), isFalse);
    expect(tester.renderObject(find.byKey(_above)), paintsNothing);

    navigator.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(_sliding(tester, _above), isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets('marks a sheet for as long as it is open', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: const RouteGlassView(key: _below, child: _glass),
      ),
    );
    showModalBottomSheet<void>(
      context: navigator.currentContext!,
      builder: (_) => const RouteGlassView(key: _above, child: _glass),
    );
    await tester.pumpAndSettle();
    expect(_sliding(tester, _above), isFalse);
    // The page below stays on screen, with its native views.
    expect(tester.renderObject(find.byKey(_above)), paints..rect());
    expect(tester.renderObject(find.byKey(_below)), paintsNothing);
  });

  testWidgets('a page in a navigator that slides counts too', (tester) async {
    final outer = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: outer, home: const SizedBox()),
    );
    outer.currentState!.push(
      _page(
        Navigator(
          onGenerateRoute: (_) =>
              _page(const RouteGlassView(key: _above, child: _glass)),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(_sliding(tester, _above), isTrue);
    await tester.pumpAndSettle();
    expect(_sliding(tester, _above), isFalse);
  });
}
