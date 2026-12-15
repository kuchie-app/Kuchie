import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/widgets/manga_description.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// Collapsed tags fill one row, then a "+N" capsule opens the rest.
void main() {
  Future<void> pump(
    WidgetTester tester,
    List<String> tags, {
    VoidCallback? onExpand,
  }) => tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 320,
            child: CollapsedSeriesTags(
              tags: tags,
              leading: null,
              onExpand: onExpand ?? () {},
              onTagTap: (_, _) {},
            ),
          ),
        ),
      ),
    ),
  );

  Set<double> lineTops(WidgetTester tester) => {
    for (final element in find.byType(SeriesGenreChip).evaluate())
      tester.getTopLeft(find.byWidget(element.widget)).dy,
  };

  testWidgets('many tags: one row and a +N that expands', (tester) async {
    final tags = [for (var i = 1; i <= 20; i++) 'Genre number $i'];
    var expanded = false;
    await pump(tester, tags, onExpand: () => expanded = true);

    expect(lineTops(tester).length, 1);
    final shown = find.byType(SeriesGenreChip).evaluate().length - 1;
    expect(shown, lessThan(tags.length));
    final more = find.text('+${tags.length - shown}', findRichText: true);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is SeriesGenreChip && widget.muted,
      ),
      findsOneWidget,
    );
    await tester.tap(
      find.byWidgetPredicate(
        (widget) => widget is SeriesGenreChip && widget.muted,
      ),
    );
    expect(expanded, isTrue);
    expect(more.evaluate().length, lessThanOrEqualTo(1));
  });

  testWidgets('few tags: all shown, no +N', (tester) async {
    await pump(tester, ['Action', 'Comedy']);
    expect(find.byType(SeriesGenreChip), findsNWidgets(2));
    expect(lineTops(tester).length, 1);
  });

  testWidgets('one very long tag stays inside the width', (tester) async {
    await pump(tester, ['A tag far too long ' * 6]);
    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.byType(SeriesGenreChip)).width,
      lessThanOrEqualTo(320),
    );
  });
}
