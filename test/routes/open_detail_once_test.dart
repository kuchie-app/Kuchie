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
}
