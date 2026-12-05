import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kuchie/src/routes/router_config.dart';
import 'package:material_ui/material_ui.dart';

class _State extends Fake implements GoRouterState {}

/// On iPad no AppBar sits at the top, so the status bar stayed black on the
/// dark theme.
void main() {
  for (final brightness in Brightness.values) {
    testWidgets('a page without an AppBar gets a readable status bar in '
        '${brightness.name}', (tester) async {
      final style = SystemUiOverlayStyle(statusBarBrightness: brightness);
      late Widget shell;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            brightness: brightness,
            appBarTheme: AppBarTheme(systemOverlayStyle: style),
          ),
          home: Builder(
            builder: (context) {
              shell = const QuickSearchRoute().builder(
                context,
                _State(),
                const SizedBox(),
              );
              return const SizedBox();
            },
          ),
        ),
      );
      final region = shell as AnnotatedRegion<SystemUiOverlayStyle>;
      expect(region.value.statusBarBrightness, brightness);
    });
  }
}
