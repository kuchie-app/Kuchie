import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/chrome/reader_top_bar.dart';
import 'package:material_ui/material_ui.dart';

Future<String> _shown(WidgetTester tester, String text, double width) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(width: width, child: MiddleEllipsisText(text)),
        ),
      ),
    ),
  );
  return tester.widget<Text>(find.byType(Text)).data!;
}

void main() {
  const url = 'https://example.org/series/a-long-series-name/chapter/18';

  testWidgets('a URL that fits is shown whole', (tester) async {
    const short = 'https://example.org/chapter/1';
    expect(await _shown(tester, short, 790), short);
  });

  testWidgets('a long URL keeps its site and its chapter', (tester) async {
    final shown = await _shown(tester, url, 300);
    expect(shown, contains('…'));
    expect(shown, startsWith('https://'));
    expect(shown, endsWith('/18'));
    expect(shown.length, lessThan(url.length));
  });
}
