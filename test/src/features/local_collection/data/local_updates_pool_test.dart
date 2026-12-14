import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';
import 'package:kuchie/src/features/local_collection/data/local_collection_services.dart';
import 'package:kuchie/src/features/local_collection/data/local_updates.dart';

void main() {
  LocalSeries book(String source, int i) => LocalSeries(
    id: localSeriesIdFor(
      origin: Uri.parse('https://store.example'),
      sourceId: source,
      mangaId: '$source-$i',
    ),
    title: '$source $i',
    chapters: const [],
  );

  test('two at a time per source, eight in all, in the order given', () async {
    final books = [
      for (var i = 0; i < 6; i++) book('a', i),
      for (var i = 0; i < 6; i++) book('b', i),
      for (var s = 0; s < 6; s++) book('s$s', 0),
    ];
    final running = <String, int>{};
    var most = 0;
    var mostPerSource = 0;
    final started = <String>[];
    final failed = await askLocalSources(books, (title) async {
      final source = title.title.split(' ').first;
      started.add(title.title);
      running[source] = (running[source] ?? 0) + 1;
      final all = running.values.fold(0, (a, b) => a + b);
      if (all > most) most = all;
      if (running[source]! > mostPerSource) mostPerSource = running[source]!;
      await Future<void>.delayed(const Duration(milliseconds: 5));
      running[source] = running[source]! - 1;
      if (title.title == 'b 3') throw StateError('unreachable');
    });
    expect(started, hasLength(books.length));
    expect(started.toSet(), hasLength(books.length));
    expect(most, 8);
    expect(mostPerSource, 2);
    expect(failed, 1);
    // A busy source doesn't hold up the others behind it.
    expect(started.take(8), [
      'a 0',
      'a 1',
      'b 0',
      'b 1',
      's0 0',
      's1 0',
      's2 0',
      's3 0',
    ]);
  });

  test('stops taking titles once stopped', () async {
    var asked = 0;
    await askLocalSources(
      [for (var i = 0; i < 20; i++) book('a', i)],
      (_) async => asked++,
      stopped: () => asked >= 4,
    );
    expect(asked, lessThan(20));
  });

  test('10,000 titles of one source are taken without rescanning', () async {
    final books = [for (var i = 0; i < 10000; i++) book('a', i)];
    final watch = Stopwatch()..start();
    var asked = 0;
    await askLocalSources(books, (_) async => asked++);
    expect(asked, 10000);
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
  });
}
