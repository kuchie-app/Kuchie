import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/widgets/chapter_check_status.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/newest_switcher_layout.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('a value that goes back and forth fades one child at a time', (
    tester,
  ) async {
    Future<void> show(int value) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: AnimatedSwitcher(
            layoutBuilder: newestSwitcherLayout,
            duration: const Duration(milliseconds: 200),
            child: Text('$value', key: ValueKey(value)),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 30));
    }

    for (final value in [1, 2, 1, 2, 3, 1, 2, 1]) {
      await show(value);
      expect(tester.takeException(), isNull);
      expect(find.byType(Text).evaluate().length, lessThanOrEqualTo(2));
      expect(find.text('$value'), findsOneWidget);
    }
    await tester.pumpAndSettle();
    expect(find.byType(Text), findsOneWidget);
  });

  testWidgets('two quick checks for chapters leave the page whole', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    const checking = (state: ChapterCheckState.checking, count: 0);
    const upToDate = (state: ChapterCheckState.upToDate, count: 0);
    for (final check in [upToDate, checking, upToDate, checking, upToDate]) {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: ChapterCheckStatus(check: check)),
        ),
      );
      await tester.pump(const Duration(milliseconds: 30));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpAndSettle();
    expect(find.text('No new chapters found'), findsOneWidget);
    semantics.dispose();
  });
}
