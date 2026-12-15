import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gql/language.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/data/updates/updates_repository.dart';
import 'package:kuchie/src/features/manga_book/domain/update_status/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/update_status/update_status_model.dart';

void main() {
  test('counts failed series without asking for the series', () async {
    Request? sent;
    final client = GraphQLClient(
      link: Link.function((request, [forward]) {
        sent = request;
        return Stream.value(
          Response(
            data: {
              '__typename': 'Query',
              'libraryUpdateStatus': {
                '__typename': 'LibraryUpdateStatus',
                'mangaUpdates': [
                  for (final status in [
                    'FAILED',
                    'COMPLETE',
                    'FAILED',
                    'SKIPPED',
                  ])
                    {'__typename': 'MangaUpdateType', 'status': status},
                ],
              },
            },
            response: const {},
          ),
        );
      }),
      cache: GraphQLCache(),
    );
    final repository = UpdatesRepository(client, client);

    expect(await repository.failedUpdateCount(), 2);
    // Resolving each series is what made the old count cost ~780 KB.
    expect(printNode(sent!.operation.document), isNot(contains('manga {')));
  });

  test('counts again once an update has run', () async {
    final feed = StreamController<UpdateProgressDto?>();
    addTearDown(feed.close);
    final repository = _Failures();
    final container = ProviderContainer(
      overrides: [
        localLibraryActiveProvider.overrideWithValue(false),
        updateProgressSocketProvider.overrideWith((ref) => feed.stream),
        updatesRepositoryProvider.overrideWithValue(repository),
      ],
    );
    addTearDown(container.dispose);
    container.listen(failedUpdateCountProvider, (_, _) {});
    expect(await container.read(failedUpdateCountProvider.future), 0);

    repository.failed = 1;
    for (final running in [false, true, true]) {
      feed.add(_progress(running));
      await pumpEventQueue();
    }
    expect(container.read(failedUpdateCountProvider).value, 0);

    feed.add(_progress(false));
    await pumpEventQueue();
    expect(container.read(failedUpdateCountProvider).value, 1);
    expect(repository.asked, 2);
  });
}

UpdateProgressDto _progress(bool running) => Fragment$UpdateProgressDto(
  isRunning: running,
  totalJobs: 7,
  finishedJobs: running ? 3 : 7,
);

class _Failures extends Fake implements UpdatesRepository {
  int failed = 0;
  int asked = 0;

  @override
  Future<int?> failedUpdateCount() async {
    asked++;
    return failed;
  }
}
