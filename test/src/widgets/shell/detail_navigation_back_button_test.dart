import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kuchie/src/widgets/shell/detail_navigation_shell_screen.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('a plain page over a tab root gets a back button that pops it', (
    tester,
  ) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (context) => Scaffold(
                    appBar: detailNavigationAppBar(
                      context,
                      title: const Text('Sync'),
                    ),
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Sync'), findsOneWidget);

    // GoRouter knows only "/", a tab root with no back button of its own.
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Sync'), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });
}
