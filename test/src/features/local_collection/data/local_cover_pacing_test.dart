import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';
import 'package:kuchie/src/features/local_collection/data/local_cover_keeper.dart';

void main() {
  late Directory root;
  late File attempts;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('kuchie-cover-pacing');
    attempts = File('${root.path}/cover-attempts.json');
  });

  tearDown(() => root.delete(recursive: true));

  List<LocalSeries> series(int count) => [
    for (var i = 0; i < count; i++)
      LocalSeries(id: 'series-$i', title: 'Series $i', chapters: const []),
  ];

  test('asks a batch per launch, then the rest, then waits', () async {
    final missing = series(localCoversPerLaunch + 50);
    final start = DateTime(2026, 12, 1);

    final first = await localCoversToAsk(missing, attempts, now: start);
    expect(first, hasLength(localCoversPerLaunch));

    // The next launch asks the ones still waiting, not the same again.
    final second = await localCoversToAsk(
      missing,
      attempts,
      now: start.add(const Duration(hours: 1)),
    );
    expect(second, hasLength(50));
    expect(
      second
          .map((b) => b.id)
          .toSet()
          .intersection(first.map((b) => b.id).toSet()),
      isEmpty,
    );

    // Everything asked lately: nothing until the retry time passes.
    expect(
      await localCoversToAsk(
        missing,
        attempts,
        now: start.add(const Duration(hours: 2)),
      ),
      isEmpty,
    );
    final later = await localCoversToAsk(
      missing,
      attempts,
      now: start.add(localCoverRetry + const Duration(hours: 1)),
    );
    // The longest waiting go first.
    expect(later.map((b) => b.id), first.map((b) => b.id));
  });

  test('an unreadable attempts file asks as on a first launch', () async {
    await attempts.writeAsString('not json');
    expect(await localCoversToAsk(series(3), attempts), hasLength(3));
  });
}
