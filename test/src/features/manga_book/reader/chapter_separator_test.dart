import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/reader_mode/infinity_continuous/infinity_continuous_feedback.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pump(WidgetTester tester, Widget separator) => tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: separator),
    ),
  );

  testWidgets('between chapters it names the finished and the current one', (
    tester,
  ) async {
    await pump(
      tester,
      const InfinityContinuousChapterSeparator(
        chapterName: 'Chapter 931',
        nextChapterName: 'Chapter 932',
        isChapterStart: false,
      ),
    );
    expect(find.text('Finished:'), findsOneWidget);
    expect(find.text('Chapter 931'), findsOneWidget);
    expect(find.text('Current:'), findsOneWidget);
    expect(find.text('Chapter 932'), findsOneWidget);
    expect(find.byType(Icon), findsNothing, reason: 'text only, no icons');
  });

  testWidgets('two releases of one chapter name their groups', (tester) async {
    await pump(
      tester,
      const InfinityContinuousChapterSeparator(
        chapterName: 'Chapter 02',
        nextChapterName: 'Chapter 02',
        chapterGroup: 'Group A',
        nextChapterGroup: 'Group B',
        isChapterStart: false,
      ),
    );
    expect(find.text('Group A'), findsOneWidget);
    expect(find.text('Group B'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Group B')).dy,
      greaterThan(tester.getTopLeft(find.text('Current:')).dy),
    );
  });

  for (final (finished, next) in [
    ('Group A', 'Group A'),
    ('Group A', ' Group A '),
    (null, ''),
  ]) {
    testWidgets('the same group is not repeated: $finished / $next', (
      tester,
    ) async {
      await pump(
        tester,
        InfinityContinuousChapterSeparator(
          chapterName: 'Chapter 01',
          nextChapterName: 'Chapter 02',
          chapterGroup: finished,
          nextChapterGroup: next,
          isChapterStart: false,
        ),
      );
      expect(find.textContaining('Group'), findsNothing);
    });
  }

  testWidgets('the slim label adds the new group', (tester) async {
    await pump(
      tester,
      const InfinityContinuousChapterSeparator(
        chapterName: 'Chapter 02',
        nextChapterName: 'Chapter 02',
        chapterGroup: 'Group A',
        nextChapterGroup: 'Group B',
        isChapterStart: false,
        alwaysShow: false,
      ),
    );
    expect(find.text('Chapter 02 · Group B'), findsOneWidget);
  });

  testWidgets('at the start it names the chapter beginning', (tester) async {
    await pump(
      tester,
      const InfinityContinuousChapterSeparator(
        chapterName: 'Chapter 931',
        isChapterStart: true,
      ),
    );
    expect(find.text('Finished:'), findsNothing);
    expect(find.text('Current:'), findsOneWidget);
    expect(find.text('Chapter 931'), findsOneWidget);
  });

  testWidgets('at the end it says nothing follows', (tester) async {
    await pump(
      tester,
      const InfinityContinuousChapterSeparator(
        chapterName: 'Chapter 936',
        isChapterStart: false,
        note: "There's no next chapter",
      ),
    );
    expect(find.text('Finished:'), findsOneWidget);
    expect(find.text('Chapter 936'), findsOneWidget);
    expect(find.text('Current:'), findsNothing);
    expect(find.text("There's no next chapter"), findsOneWidget);
  });

  testWidgets('while the next chapter loads it shows a spinner', (
    tester,
  ) async {
    await pump(
      tester,
      const InfinityContinuousChapterSeparator(
        chapterName: 'Chapter 931',
        nextChapterName: 'Chapter 932',
        isChapterStart: false,
        loadingNext: true,
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Loading next chapter...'), findsOneWidget);
    expect(find.text('Chapter 932'), findsOneWidget);
  });

  testWidgets('the slim transition also shows the spinner', (tester) async {
    await pump(
      tester,
      const InfinityContinuousChapterSeparator(
        chapterName: 'Chapter 931',
        nextChapterName: 'Chapter 932',
        isChapterStart: false,
        alwaysShow: false,
        loadingNext: true,
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('without a load there is no spinner', (tester) async {
    await pump(
      tester,
      const InfinityContinuousChapterSeparator(
        chapterName: 'Chapter 931',
        nextChapterName: 'Chapter 932',
        isChapterStart: false,
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
