// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import '../local_track_store.dart';
import 'local_tracker.dart';

/// Status values as Mihon and Suwayomi number Kitsu's.
abstract final class KitsuStatus {
  static const reading = 1;
  static const completed = 2;
  static const onHold = 3;
  static const dropped = 4;
  static const planToRead = 5;

  static const _remote = {
    reading: 'CURRENT',
    completed: 'COMPLETED',
    onHold: 'ON_HOLD',
    dropped: 'DROPPED',
    planToRead: 'PLANNED',
  };

  static String toRemote(int status) => _remote[status] ?? 'CURRENT';

  static int fromRemote(String? status) =>
      _remote.entries
          .where((e) => e.value == status)
          .map((e) => e.key)
          .firstOrNull ??
      reading;
}

/// Kitsu: signs in with email and password through the client Kitsu
/// publishes for apps, and talks GraphQL.
class KitsuTracker extends HttpTracker with GraphQlTracker {
  KitsuTracker({super.client});

  static const trackerId = 3;

  static const _clientId =
      'dd031b32d2f56c990b1425efe6c42ad847e7fe3ab46bf1299f05ecd856bdb7dd';
  static const _clientSecret =
      '54d7307928f63414defd96399fc31ba847961ceaecef3a5fd93144e960c0e151';
  static final _tokenUrl = Uri.parse('https://kitsu.io/api/oauth/token');

  @override
  int get id => trackerId;
  @override
  String get name => 'Kitsu';
  @override
  String get icon => 'asset:assets/trackers/kitsu.png';
  @override
  TrackerSignIn get signIn => TrackerSignIn.password;
  @override
  bool get supportsPrivate => true;

  @override
  Uri get graphQlUrl => Uri.parse('https://kitsu.io/api/graphql');

  @override
  List<(String, int)> get statuses => const [
    ('Reading', KitsuStatus.reading),
    ('Completed', KitsuStatus.completed),
    ('On hold', KitsuStatus.onHold),
    ('Dropped', KitsuStatus.dropped),
    ('Plan to read', KitsuStatus.planToRead),
  ];
  @override
  int get reading => KitsuStatus.reading;
  @override
  int get completed => KitsuStatus.completed;
  @override
  int get planToRead => KitsuStatus.planToRead;

  /// Kitsu keeps ratings 2–20; they show as 1–10 in half steps.
  @override
  double get scoreMax => 20;
  @override
  List<String> scores(TrackerSession? session) => [
    '0',
    for (var i = 2; i <= 20; i++) _half(i),
  ];
  static String _half(num rating) {
    final value = rating / 2;
    return value == value.roundToDouble()
        ? '${value.toInt()}'
        : value.toStringAsFixed(1);
  }

  @override
  double scoreValue(String picked, TrackerSession? session) {
    final value = double.tryParse(picked) ?? 0;
    return value < 1 ? 0 : (value * 2).roundToDouble();
  }

  @override
  String displayScore(double score, TrackerSession? session) =>
      score < 2 ? '0' : _half(score.round());

  Future<TrackerSession> _token(Map<String, String> form) async {
    final response = await client.post(
      _tokenUrl,
      headers: {'User-Agent': HttpTracker.userAgent},
      body: {...form, 'client_id': _clientId, 'client_secret': _clientSecret},
    );
    if (response.statusCode == 400 || response.statusCode == 401) {
      if (form['grant_type'] == 'refresh_token') {
        throw TrackerUnauthorized(name);
      }
      // Kitsu answers a wrong username or password with OAuth's long, generic
      // invalid_grant text.
      if (response.body.contains('invalid_grant')) {
        throw TrackerException(name, 'username or password is wrong');
      }
      throw TrackerException(name, errorMessage(response));
    }
    final json = decode(response) as Map;
    final seconds = (json['expires_in'] as num?)?.toInt();
    return TrackerSession(
      access: json['access_token'] as String,
      refresh: json['refresh_token'] as String? ?? '',
      expiresAt: seconds == null
          ? null
          : DateTime.now().add(Duration(seconds: seconds)),
    );
  }

  @override
  Future<TrackerSession> signInWithPassword(String username, String password) =>
      _token({
        'grant_type': 'password',
        'username': username,
        'password': password,
      });

  @override
  Future<TrackerSession> refresh(TrackerSession session) {
    if (session.refresh.isEmpty) throw TrackerUnauthorized(name);
    return _token({
      'grant_type': 'refresh_token',
      'refresh_token': session.refresh,
    });
  }

  static const _manga = '''
    id slug chapterCount status subtype
    titles { preferred }
    posterImage { original { url } }
    description(locales: "en")
  ''';

  static const _entryFields =
      'id private progress rating status startedAt finishedAt';

  static String _words(Object? value) {
    final text = '${value ?? ''}'.replaceAll('_', ' ').toLowerCase();
    return text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
  }

  static String _description(Object? value) => plainText(switch (value) {
    final String text => text,
    final Map map => '${map['en'] ?? map.values.firstOrNull ?? ''}',
    _ => '',
  });

  static TrackerTitle _title(Map manga) {
    final entry = manga['myLibraryEntry'];
    final poster = manga['posterImage'] as Map?;
    return TrackerTitle(
      remoteId: '${manga['id']}',
      title: '${(manga['titles'] as Map?)?['preferred'] ?? ''}',
      url: 'https://kitsu.app/manga/${manga['slug'] ?? manga['id']}',
      cover: '${(poster?['original'] as Map?)?['url'] ?? ''}',
      summary: _description(manga['description']),
      totalChapters: (manga['chapterCount'] as num?)?.toInt() ?? 0,
      type: _words(manga['subtype']),
      status: _words(manga['status']),
      entry: entry is Map ? _entry(entry) : null,
    );
  }

  static TrackerEntry _entry(Map entry) => TrackerEntry(
    status: KitsuStatus.fromRemote(entry['status'] as String?),
    score: (entry['rating'] as num?)?.toDouble() ?? 0,
    chaptersRead: (entry['progress'] as num?)?.toDouble() ?? 0,
    startDate: isoDateEpoch(entry['startedAt'] as String?),
    finishDate: isoDateEpoch(entry['finishedAt'] as String?),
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
      query (\$query: String!) {
        searchMangaByTitle(title: \$query, first: 20) { nodes { $_manga } }
      }''',
      {'query': query},
    );
    final nodes =
        (data['searchMangaByTitle'] as Map?)?['nodes'] as List? ?? const [];
    return [
      for (final node in nodes.whereType<Map>())
        if (node['subtype'] != 'NOVEL') _title(node),
    ];
  }

  @override
  Future<TrackerTitle> title(TrackerSession session, String remoteId) async {
    final data = await graphQl(
      session,
      '''
      query (\$id: ID!) {
        findMangaById(id: \$id) { $_manga myLibraryEntry { $_entryFields } }
      }''',
      {'id': remoteId},
    );
    final manga = data['findMangaById'];
    if (manga is! Map) throw TrackerException(name, 'title not found');
    return _title(manga);
  }

  static String? _isoDay(String epoch) {
    final day = epochDate(epoch);
    return day == null
        ? null
        : DateTime.utc(day.year, day.month, day.day).toIso8601String();
  }

  /// The payload's own errors, as Kitsu answers 200 with them.
  void _payloadErrors(Object? payload) {
    if (payload is! Map) return;
    if (payload['errors'] case [final Map first, ...]) {
      throw TrackerException(name, '${first['message'] ?? 'not saved'}');
    }
  }

  @override
  Future<TrackerEntry> save(
    TrackerSession session,
    LocalTrackRecord? before,
    LocalTrackRecord next,
  ) async {
    final rating = next.score >= 2 ? next.score.round() : null;
    var libraryId = next.libraryId;
    if (libraryId.isEmpty && before != null) {
      libraryId = (await title(session, next.remoteId)).entry?.libraryId ?? '';
    }
    if (libraryId.isEmpty) {
      final data = await graphQl(
        session,
        '''
        mutation (\$mediaId: ID!, \$status: LibraryEntryStatusEnum!,
            \$progress: Int!, \$private: Boolean!, \$rating: Int) {
          libraryEntry {
            create(input: { mediaId: \$mediaId, mediaType: MANGA,
                status: \$status, progress: \$progress, private: \$private,
                rating: \$rating }) {
              errors { message }
              libraryEntry { $_entryFields }
            }
          }
        }''',
        {
          'mediaId': next.remoteId,
          'status': KitsuStatus.toRemote(next.status),
          'progress': next.lastChapterRead.toInt(),
          'private': next.private,
          'rating': rating,
        },
      );
      final payload = (data['libraryEntry'] as Map?)?['create'];
      _payloadErrors(payload);
      final entry = (payload as Map?)?['libraryEntry'];
      if (entry is! Map) throw TrackerException(name, 'not saved');
      // A new entry takes dates only through an update.
      if (next.startDate == '0' && next.finishDate == '0') return _entry(entry);
      return save(session, next, next.copyWith(libraryId: '${entry['id']}'));
    }
    final data = await graphQl(
      session,
      '''
      mutation (\$id: ID!, \$status: LibraryEntryStatusEnum!, \$progress: Int!,
          \$private: Boolean!, \$rating: Int, \$startedAt: ISO8601DateTime,
          \$finishedAt: ISO8601DateTime) {
        libraryEntry {
          update(input: { id: \$id, status: \$status, progress: \$progress,
              private: \$private, rating: \$rating, startedAt: \$startedAt,
              finishedAt: \$finishedAt }) {
            errors { message }
            libraryEntry { $_entryFields }
          }
        }
      }''',
      {
        'id': libraryId,
        'status': KitsuStatus.toRemote(next.status),
        'progress': next.lastChapterRead.toInt(),
        'private': next.private,
        'rating': rating,
        'startedAt': _isoDay(next.startDate),
        'finishedAt': _isoDay(next.finishDate),
      },
    );
    final payload = (data['libraryEntry'] as Map?)?['update'];
    _payloadErrors(payload);
    final entry = (payload as Map?)?['libraryEntry'];
    if (entry is! Map) throw TrackerException(name, 'not saved');
    return _entry(entry);
  }

  @override
  Future<void> delete(TrackerSession session, LocalTrackRecord record) async {
    var libraryId = record.libraryId;
    if (libraryId.isEmpty) {
      libraryId =
          (await title(session, record.remoteId)).entry?.libraryId ?? '';
    }
    if (libraryId.isEmpty) return;
    try {
      final data = await graphQl(
        session,
        r'''
        mutation ($id: ID!) {
          libraryEntry { delete(input: { id: $id }) { errors { message } } }
        }''',
        {'id': libraryId},
      );
      _payloadErrors((data['libraryEntry'] as Map?)?['delete']);
    } on TrackerException catch (e) {
      // Kitsu answers an error for an entry already gone.
      if (!e.message.contains("Couldn't find")) rethrow;
    }
  }
}
