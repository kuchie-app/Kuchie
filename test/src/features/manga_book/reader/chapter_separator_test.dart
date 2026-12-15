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

  testWidgets('the start label sits on the top bar row, loading or not', (
    tester,
  ) async {
    const top = 59.0;
    Future<double> centre(Widget Function(Widget label) host) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(400, 800),
              padding: EdgeInsets.only(top: top),
              viewPadding: EdgeInsets.only(top: top),
            ),
            child: Scaffold(
              body: host(const ReaderChapterStartLabel(chapterName: 'Ch 7')),
            ),
          ),
        ),
      );
      final a = tester.getRect(find.text('Current:'));
      final b = tester.getRect(find.text('Ch 7'));
      return (a.top + b.bottom) / 2;
    }

    // The top bar's chapter button: top + 4, 48 high.
    const row = top + 4 + 24;
    // Above the first page, in the scrolling strip.
    final strip = await centre(
      (label) => ListView(
        padding: EdgeInsets.zero,
        children: [label, const SizedBox(height: 900)],
      ),
    );
    // On the loading screen, pinned to the top of a full-height stack.
    final loading = await centre(
      (label) => Stack(
        children: [Align(alignment: Alignment.topCenter, child: label)],
      ),
    );
    expect(strip, moreOrLessEquals(row, epsilon: 1));
    expect(loading, moreOrLessEquals(row, epsilon: 1));
  });
}
