// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import '../local_track_store.dart';
import 'local_tracker.dart';

/// Kuchie's own AniList client, registered with the redirect
/// kuchie://tracking/anilist. The implicit grant needs no secret, so none is
/// kept here.
const kAniListClientId = String.fromEnvironment(
  'ANILIST_CLIENT_ID',
  defaultValue: '60572',
);

/// Status values as Mihon and Suwayomi number AniList's.
abstract final class AniListStatus {
  static const reading = 1;
  static const completed = 2;
  static const onHold = 3;
  static const dropped = 4;
  static const planToRead = 5;
  static const rereading = 6;

  static const _remote = {
    reading: 'CURRENT',
    completed: 'COMPLETED',
    onHold: 'PAUSED',
    dropped: 'DROPPED',
    planToRead: 'PLANNING',
    rereading: 'REPEATING',
  };

  static String toRemote(int status) => _remote[status] ?? 'CURRENT';

  static int fromRemote(String? status) =>
      _remote.entries
          .where((e) => e.value == status)
          .map((e) => e.key)
          .firstOrNull ??
      reading;
}

/// AniList's score formats; scores are kept as POINT_100.
abstract final class AniListScore {
  static const formatKey = 'scoreFormat';

  static String _format(TrackerSession? session) =>
      session?.extra[formatKey] ?? 'POINT_10';

  static List<String> list(TrackerSession? session) =>
      switch (_format(session)) {
        'POINT_100' => wholeScores(100),
        'POINT_10_DECIMAL' => [
          for (var i = 0; i <= 100; i++) (i / 10).toStringAsFixed(1),
        ],
        'POINT_5' => [for (var i = 0; i <= 5; i++) '$i ★'],
        'POINT_3' => const ['-', '😦', '😐', '😊'],
        _ => wholeScores(10),
      };

  static double value(String picked, TrackerSession? session) {
    final index = list(session).indexOf(picked);
    if (index <= 0) return 0;
    return switch (_format(session)) {
      'POINT_100' => index.toDouble(),
      'POINT_10_DECIMAL' => index.toDouble(),
      'POINT_5' => index * 20.0 - 10,
      'POINT_3' => index * 25.0 + 10,
      _ => index * 10.0,
    };
  }

  static String display(double score, TrackerSession? session) =>
      switch (_format(session)) {
        'POINT_100' => '${score.round()}',
        'POINT_10_DECIMAL' => (score / 10).toStringAsFixed(1),
        'POINT_5' => score <= 0 ? '0 ★' : '${((score + 10) / 20).floor()} ★',
        'POINT_3' =>
          score <= 0
              ? '-'
              : score <= 35
              ? '😦'
              : score <= 60
              ? '😐'
              : '😊',
        _ => '${(score / 10).round()}',
      };
}

class AniListTracker extends HttpTracker with GraphQlTracker {
  AniListTracker({super.client, this.clientId = kAniListClientId});

  final String clientId;

  static const trackerId = 2;

  @override
  int get id => trackerId;
  @override
  String get name => 'AniList';
  @override
  String get icon => 'asset:assets/trackers/anilist.png';
  @override
  TrackerSignIn get signIn => TrackerSignIn.web;
  @override
  bool get available => clientId.isNotEmpty;
  @override
  bool get supportsPrivate => true;

  @override
  Uri get graphQlUrl => Uri.parse('https://graphql.anilist.co');

  @override
  List<(String, int)> get statuses => const [
    ('Reading', AniListStatus.reading),
    ('Completed', AniListStatus.completed),
    ('On hold', AniListStatus.onHold),
    ('Dropped', AniListStatus.dropped),
    ('Plan to read', AniListStatus.planToRead),
    ('Rereading', AniListStatus.rereading),
  ];
  @override
  int get reading => AniListStatus.reading;
  @override
  int get completed => AniListStatus.completed;
  @override
  int get planToRead => AniListStatus.planToRead;
  @override
  int get rereading => AniListStatus.rereading;

  @override
  double get scoreMax => 100;
  @override
  List<String> scores(TrackerSession? session) => AniListScore.list(session);
  @override
  double scoreValue(String picked, TrackerSession? session) =>
      AniListScore.value(picked, session);
  @override
  String displayScore(double score, TrackerSession? session) =>
      AniListScore.display(score, session);

  /// The token comes back in the address's fragment and lasts a year;
  /// AniList gives no refresh token.
  @override
  Future<TrackerSession?> signInOnWeb(WebSignInOpener open) async {
    final back = await open(
      Uri.parse('https://anilist.co/api/v2/oauth/authorize').replace(
        queryParameters: {'client_id': clientId, 'response_type': 'token'},
      ),
    );
    if (back == null) return null;
    final answer = Uri.splitQueryString(back.fragment);
    final token = answer['access_token'];
    if (token == null || token.isEmpty) {
      throw TrackerException(
        name,
        answer['error_description'] ?? answer['error'] ?? 'sign-in failed',
      );
    }
    final seconds = int.tryParse(answer['expires_in'] ?? '');
    final session = TrackerSession(
      access: token,
      expiresAt: seconds == null
          ? null
          : DateTime.now().add(Duration(seconds: seconds)),
    );
    final viewer = (await graphQl(session, _viewerQuery))['Viewer'] as Map?;
    return session.withExtra({
      'userId': '${viewer?['id'] ?? ''}',
      AniListScore.formatKey:
          '${(viewer?['mediaListOptions'] as Map?)?['scoreFormat'] ?? 'POINT_10'}',
    });
  }

  static const _viewerQuery =
      'query { Viewer { id mediaListOptions { scoreFormat } } }';

  static const _media = '''
    id siteUrl format status chapters
    title { userPreferred }
    coverImage { large }
    description(asHtml: false)
  ''';

  static const _entryFields = '''
    id status progress private
    scoreRaw: score(format: POINT_100)
    startedAt { year month day }
    completedAt { year month day }
  ''';

  static String _words(Object? value) {
    final text = '${value ?? ''}'.replaceAll('_', ' ').toLowerCase();
    return text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
  }

  static TrackerTitle _title(Map media) {
    final entry = media['mediaListEntry'];
    return TrackerTitle(
      remoteId: '${media['id']}',
      title: '${(media['title'] as Map?)?['userPreferred'] ?? ''}',
      url: '${media['siteUrl'] ?? 'https://anilist.co/manga/${media['id']}'}',
      cover: '${(media['coverImage'] as Map?)?['large'] ?? ''}',
      summary: plainText(media['description'] as String?),
      totalChapters: (media['chapters'] as num?)?.toInt() ?? 0,
      type: _words(media['format']),
      status: _words(media['status']),
      entry: entry is Map ? _entry(entry) : null,
    );
  }

  static String _fuzzyDate(Object? date) {
    if (date is! Map) return '0';
    final y = date['year'], m = date['month'], d = date['day'];
    if (y is! int || m is! int || d is! int) return '0';
    return dayEpoch(DateTime(y, m, d));
  }

  static Map<String, int?> _fuzzyInput(String epoch) {
    final day = epochDate(epoch);
    return {'year': day?.year, 'month': day?.month, 'day': day?.day};
  }

  static TrackerEntry _entry(Map entry) => TrackerEntry(
    status: AniListStatus.fromRemote(entry['status'] as String?),
    score: (entry['scoreRaw'] as num?)?.toDouble() ?? 0,
    chaptersRead: (entry['progress'] as num?)?.toDouble() ?? 0,
    startDate: _fuzzyDate(entry['startedAt']),
    finishDate: _fuzzyDate(entry['completedAt']),
    libraryId: '${entry['id'] ?? ''}',
    private: entry['private'] as bool? ?? false,
  );

  @override
  Future<List<TrackerTitle>> search(
    TrackerSession session,
    String query,
  ) async {
    final data = await graphQl(
      session,
      '''
      query (\$search: String) {
        Page(perPage: 30) {
          media(search: \$search, type: MANGA, format_not_in: [NOVEL]) { $_media }
        }
      }''',
      {'search': query},
    );
    final media = (data['Page'] as Map?)?['media'] as List? ?? const [];
    return [for (final item in media.whereType<Map>()) _title(item)];
  }

  @override
  Future<TrackerTitle> title(TrackerSession session, String remoteId) async {
    final data = await graphQl(
      session,
      '''
      query (\$id: Int) {
        Media(id: \$id, type: MANGA) { $_media mediaListEntry { $_entryFields } }
      }''',
      {'id': int.parse(remoteId)},
    );
    final media = data['Media'];
    if (media is! Map) throw TrackerException(name, 'title not found');
    return _title(media);
  }

  /// Saves the whole entry by its title; AniList makes it when missing.
  @override
  Future<TrackerEntry> save(
    TrackerSession session,
    LocalTrackRecord? before,
    LocalTrackRecord next,
  ) async {
    final data = await graphQl(
      session,
      '''
      mutation (\$mediaId: Int, \$status: MediaListStatus, \$progress: Int,
          \$scoreRaw: Int, \$private: Boolean, \$startedAt: FuzzyDateInput,
          \$completedAt: FuzzyDateInput) {
        SaveMediaListEntry(mediaId: \$mediaId, status: \$status,
            progress: \$progress, scoreRaw: \$scoreRaw, private: \$private,
            startedAt: \$startedAt, completedAt: \$completedAt) { $_entryFields }
      }''',
      {
        'mediaId': int.parse(next.remoteId),
        'status': AniListStatus.toRemote(next.status),
        'progress': next.lastChapterRead.toInt(),
        'scoreRaw': next.score.round(),
        'private': next.private,
        'startedAt': _fuzzyInput(next.startDate),
        'completedAt': _fuzzyInput(next.finishDate),
      },
    );
    final saved = data['SaveMediaListEntry'];
    if (saved is! Map) throw TrackerException(name, 'not saved');
    return _entry(saved);
  }

  @override
  Future<void> delete(TrackerSession session, LocalTrackRecord record) async {
    var libraryId = record.libraryId;
    if (libraryId.isEmpty) {
      libraryId =
          (await title(session, record.remoteId)).entry?.libraryId ?? '';
    }
    if (libraryId.isEmpty) return;
    await graphQl(
      session,
      r'mutation ($id: Int) { DeleteMediaListEntry(id: $id) { deleted } }',
      {'id': int.parse(libraryId)},
    );
  }
}
