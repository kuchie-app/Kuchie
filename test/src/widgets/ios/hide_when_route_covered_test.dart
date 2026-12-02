import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/widgets/ios/hide_when_route_covered.dart';
import 'package:material_ui/material_ui.dart';

const _glass = Key('glass');

// A fully covered page is offstage, so look past that.
bool _shown(WidgetTester tester) => tester
    .widget<Visibility>(
      find.ancestor(
        of: find.byKey(_glass, skipOffstage: false),
        matching: find.byType(Visibility, skipOffstage: false),
      ),
    )
    .visible;

Route<void> _page(Widget child) =>
    MaterialPageRoute<void>(builder: (_) => Scaffold(body: child));

void main() {
  testWidgets('hides while a page covers it and returns after back', (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: const HideWhenRouteCovered(child: SizedBox(key: _glass)),
      ),
    );
    expect(_shown(tester), isTrue);

    navigator.currentState!.push(_page(const Text('Upcoming')));
    await tester.pump();
    // Hidden from the first frame of the push, not only once it settles.
    expect(_shown(tester), isFalse);
    await tester.pumpAndSettle();
    expect(_shown(tester), isFalse);

    navigator.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    // Still hidden mid-transition, while the page slides off.
    expect(_shown(tester), isFalse);
    await tester.pumpAndSettle();
    expect(_shown(tester), isTrue);
  });

  testWidgets('a page over the outer navigator hides a nested tab page', (
    tester,
  ) async {
    final outer = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: outer,
        // The tab shell: its own navigator whose page holds the toolbar.
        home: Navigator(
          onGenerateRoute: (_) =>
              _page(const HideWhenRouteCovered(child: SizedBox(key: _glass))),
        ),
      ),
    );
    expect(_shown(tester), isTrue);

    outer.currentState!.push(_page(const Text('Detail')));
    await tester.pumpAndSettle();
    expect(_shown(tester), isFalse);

    outer.currentState!.pop();
    await tester.pumpAndSettle();
    expect(_shown(tester), isTrue);
  });

  testWidgets('a dialog keeps it shown', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: const HideWhenRouteCovered(child: SizedBox(key: _glass)),
      ),
    );
    showDialog<void>(
      context: navigator.currentContext!,
      builder: (_) => const AlertDialog(content: Text('Hi')),
    );
    await tester.pumpAndSettle();
    expect(_shown(tester), isTrue);
  });
}
