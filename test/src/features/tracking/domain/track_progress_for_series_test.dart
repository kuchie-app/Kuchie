// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/offline/data/offline_repository.dart';
import 'package:kuchie/src/features/tracking/controller/manga_track_records_controller.dart';
import 'package:kuchie/src/features/tracking/data/graphql/__generated__/query.graphql.dart';
import 'package:kuchie/src/features/tracking/data/tracker_repository.dart';
import 'package:kuchie/src/features/tracking/domain/track_progress_gate.dart';
import 'package:kuchie/src/features/tracking/domain/tracking_settings_providers.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Holds each send open until the test lets it finish, to see how many run
/// at once.
class _Trackers extends TrackerRepository {
  _Trackers()
    : super(
        GraphQLClient(
          link: HttpLink('http://localhost:0'),
          cache: GraphQLCache(),
        ),
      );

  final sent = <int>[];
  final pending = <Completer<void>>[];
  int running = 0;
  int mostAtOnce = 0;

  @override
  Future<void> trackProgress(int mangaId) async {
    sent.add(mangaId);
    running++;
    if (running > mostAtOnce) mostAtOnce = running;
    final done = Completer<void>();
    pending.add(done);
    await done.future;
    running--;
  }
}

class _Manual extends UpdateProgressManualMarkRead {
  @override
  bool? build() => true;
}

Fragment$TrackRecordDto _record() => Fragment$TrackRecordDto(
  id: 1,
  trackerId: 1,
  remoteId: '1',
  title: 'Example',
  remoteUrl: 'https://example.test',
  status: 0,
  lastChapterRead: 0,
  totalChapters: 0,
  score: 0,
  displayScore: '',
  startDate: '',
  finishDate: '',
  private: false,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('sends one series at a time, once each, none for unbound', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final trackers = _Trackers();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        offlineActiveProvider.overrideWithValue(false),
        trackerRepositoryProvider.overrideWithValue(trackers),
        updateProgressManualMarkReadProvider.overrideWith(_Manual.new),
        for (final id in [1, 2, 3])
          mangaTrackRecordsProvider(
            mangaId: id,
          ).overrideWith((_) async => id == 2 ? const [] : [_record()]),
      ],
    );
    addTearDown(container.dispose);

    final all = trackProgressForSeries(container.read, [1, 2, 3, 1]);
    await pumpEventQueue();
    expect(trackers.sent, [1]);

    trackers.pending.last.complete();
    await pumpEventQueue();
    // Series 2 has no tracker bound, so series 3 comes next.
    expect(trackers.sent, [1, 3]);

    trackers.pending.last.complete();
    await all;
    expect(trackers.sent, [1, 3]);
    expect(trackers.mostAtOnce, 1);
  });
}
