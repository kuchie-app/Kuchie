import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/local_page_gate.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/reader_page_loader.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const first = 'file:///tmp/kuchie-test/first.jpg';
  const second = 'file:///tmp/kuchie-test/second.jpg';

  tearDown(() {
    localPagePreparers
      ..remove(first)
      ..remove(second);
  });

  testWidgets('one Retry tries every failed page again', (tester) async {
    final calls = <String, int>{first: 0, second: 0};
    var online = false;
    for (final url in [first, second]) {
      localPagePreparers[url] = (uri) async {
        calls[uri] = calls[uri]! + 1;
        if (!online) throw const SocketException('offline');
        return File(Uri.parse(uri).toFilePath());
      };
    }

    Widget gate(String url, int page) => SizedBox(
      height: 300,
      child: LocalPageGate(
        url: url,
        loading: const Text('loading'),
        failed: (_) => ReaderPageError(pageNumber: page),
        child: Text('page $page'),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(children: [gate(first, 1), gate(second, 2)]),
            ),
          ),
        ),
      ),
    );
    // Each page tries three times by itself (0.6 s, then 1.2 s apart).
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(find.byType(ReaderPageError), findsNWidgets(2));
    expect(calls, {first: 3, second: 3});

    online = true;
    await tester.tap(find.text('Retry').first);
    await tester.pump();
    await tester.pump();
    expect(find.text('page 1'), findsOneWidget);
    expect(find.text('page 2'), findsOneWidget);
    expect(calls, {first: 4, second: 4});
  });
}
