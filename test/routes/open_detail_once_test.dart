import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/routes/router_config.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('taps while a page is opening open it once', (tester) async {
    final ready = Completer<void>();
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    Future<Route<void>> slow() async {
      await ready.future;
      return MaterialPageRoute<void>(builder: (_) => const Text('Page'));
    }

    unawaited(openDetailOnce(context, 'page', slow));
    unawaited(openDetailOnce(context, 'page', slow));
    unawaited(openDetailOnce(context, 'page', slow));
    ready.complete();
    await tester.pumpAndSettle();
    expect(find.text('Page'), findsOneWidget);

    // While it is open, another tap does nothing; after back, it opens again.
    unawaited(openDetailOnce(context, 'page', slow));
    await tester.pumpAndSettle();
    expect(find.text('Page'), findsOneWidget);
    Navigator.of(tester.element(find.text('Page'))).pop();
    await tester.pumpAndSettle();
    expect(find.text('Page'), findsNothing);
    unawaited(openDetailOnce(context, 'page', slow));
    await tester.pumpAndSettle();
    expect(find.text('Page'), findsOneWidget);
  });

  testWidgets('a page opened from a page that covers the shell goes on top', (
    tester,
  ) async {
    final inner = GlobalKey<NavigatorState>();
    late BuildContext shellWidget;
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            Builder(
              builder: (c) {
                shellWidget = c;
                return const SizedBox(height: 10);
              },
            ),
            Expanded(
              child: Navigator(
                key: inner,
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (_) => const Text('Tab page'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    final root = tester.state<NavigatorState>(find.byType(Navigator).first);
    final innerNav = inner.currentState!;
    final tabPage = tester.element(find.text('Tab page'));

    // A tab page and the shell itself keep the shared navigator.
    expect(uncoveredNavigator(tabPage, innerNav), same(innerNav));
    expect(uncoveredNavigator(shellWidget, innerNav), same(innerNav));

    // Translation pushed on the root covers the shell: Set up goes on top.
    unawaited(
      root.push(
        MaterialPageRoute<void>(builder: (_) => const Text('Translation')),
      ),
    );
    await tester.pumpAndSettle();
    final translation = tester.element(find.text('Translation'));
    expect(uncoveredNavigator(translation, innerNav), same(root));
  });
}
