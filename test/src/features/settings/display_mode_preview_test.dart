import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/enum.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_controller.dart';
import 'package:kuchie/src/features/settings/presentation/library/widgets/library_display/display_mode_page.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The grid previews took the page's top inset (status bar and title, kept
/// so the list scrolls under the title) as their own padding, so the covers
/// sank to the bottom of the preview and were cut off. They now show two
/// whole rows of five covers.
void main() {
  for (final mode in [
    DisplayMode.grid,
    DisplayMode.comfortableGrid,
    DisplayMode.coverOnly,
  ]) {
    testWidgets('the ${mode.name} preview shows two whole rows', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(const {});
      final prefs = await SharedPreferences.getInstance();
      tester.view
        ..physicalSize = const Size(402, 874) * 3
        ..devicePixelRatio = 3
        ..padding = FakeViewPadding(top: 62 * 3, bottom: 34 * 3);
      addTearDown(tester.view.reset);
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);
      container.read(libraryDisplayModeProvider.notifier).update(mode);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: DisplayModePage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final preview = find.byWidgetPredicate(
        (widget) => widget.runtimeType.toString() == '_LibraryPreview',
      );
      expect(preview, findsOneWidget);
      final box = tester.getRect(preview).deflate(18 - 0.5);
      final covers = find.descendant(
        of: preview,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Container &&
              (widget.decoration as BoxDecoration?)?.borderRadius ==
                  BorderRadius.circular(6),
        ),
      );
      final rects = [
        for (final e in covers.evaluate())
          tester.getRect(find.byElementPredicate((x) => x == e)),
      ];
      expect(rects, hasLength(10));
      expect({for (final rect in rects) rect.top}, hasLength(2));
      for (final rect in rects) {
        expect(box.contains(rect.topLeft), isTrue, reason: '$rect in $box');
        expect(box.contains(rect.bottomRight), isTrue, reason: '$rect in $box');
      }
    });
  }
}
