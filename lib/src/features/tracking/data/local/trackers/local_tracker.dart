// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../local_track_store.dart';

/// Opens [authorize] in a sign-in sheet and gives the URL it was sent back
/// to, or null when the user closed it.
typedef WebSignInOpener = Future<Uri?> Function(Uri authorize);

/// The tracker refused the sign-in: it expired or was revoked.
class TrackerUnauthorized implements Exception {
  const TrackerUnauthorized(this.tracker);
  final String tracker;

  @override
  String toString() => '$tracker: please log in again';
}

class TrackerException implements Exception {
  const TrackerException(this.tracker, this.message);
  final String tracker;
  final String message;

  @override
  String toString() => '$tracker: $message';
}

/// A sign-in, kept in the keychain as JSON. [extra] holds what a tracker
/// needs besides the token (its user id, its score format).
class TrackerSession {
  const TrackerSession({
    required this.access,
    this.refresh = '',
    this.expiresAt,
    this.extra = const {},
  });

  factory TrackerSession.fromJson(Map<String, dynamic> json) {
    final expires = json['expiresAt'];
    return TrackerSession(
      access: json['access'] as String,
      refresh: json['refresh'] as String? ?? '',
      expiresAt: expires is int
          ? DateTime.fromMillisecondsSinceEpoch(expires)
          : null,
      extra: {
        for (final MapEntry(:key, :value)
            in (json['extra'] as Map? ?? const {}).entries)
          '$key': '$value',
      },
    );
  }

  final String access;
  final String refresh;

  /// Null when the token does not run out on its own.
  final DateTime? expiresAt;
  final Map<String, String> extra;

  bool get expiresSoon =>
      expiresAt?.isBefore(DateTime.now().add(const Duration(minutes: 1))) ??
      false;

  TrackerSession withExtra(Map<String, String> more) => TrackerSession(
    access: access,
    refresh: refresh,
    expiresAt: expiresAt,
    extra: {...extra, ...more},
  );

  Map<String, dynamic> toJson() => {
    'access': access,
    'refresh': refresh,
    if (expiresAt != null) 'expiresAt': expiresAt!.millisecondsSinceEpoch,
    if (extra.isNotEmpty) 'extra': extra,
  };
}

/// The user's entry for a title on a tracker's list, in the tracker's own
/// status values and score scale. Dates are epoch milliseconds as text, "0"
/// when unset.
class TrackerEntry {
  const TrackerEntry({
    required this.status,
    this.score = 0,
    this.chaptersRead = 0,
    this.startDate = '0',
    this.finishDate = '0',
    this.libraryId = '',
    this.private = false,
  });

  final int status;
  final double score;
  final double chaptersRead;
  final String startDate;
  final String finishDate;
  final String libraryId;
  final bool private;
}

/// A title as a tracker lists it, with the user's entry when it is on
/// their list.
class TrackerTitle {
  const TrackerTitle({
    required this.remoteId,
    required this.title,
    required this.url,
    this.cover = '',
    this.summary = '',
    this.totalChapters = 0,
    this.type = '',
    this.status = '',
    this.entry,
  });

  final String remoteId;
  final String title;
  final String url;
  final String cover;
  final String summary;

  /// 0 while the tracker does not know the count.
  final int totalChapters;
  final String type;
  final String status;
  final TrackerEntry? entry;
}

/// How a tracker signs in.
enum TrackerSignIn {
  /// The tracker's own page in iOS's sign-in sheet.
  web,

  /// A username (or email) and password, sent to the tracker once.
  password,
}

/// One of Kuchie's own trackers. Ids are Mihon's and Suwayomi's, so the
/// Library reads the statuses alike in both modes.
abstract class LocalTracker {
  int get id;
  String get name;
  String get icon;
  TrackerSignIn get signIn;

  /// False while the app has no client registered with the tracker, which
  /// hides it.
  bool get available => true;

  /// Listed as coming soon, unusable, while not [available].
  bool get comingSoon => false;

  bool get supportsDeletion => true;
  bool get supportsReadingDates => true;
  bool get supportsPrivate => false;

  /// Status names and values, in the order the screens show them.
  List<(String, int)> get statuses;
  int get reading;
  int get completed;
  int get planToRead;

  /// Null when the tracker has no Rereading.
  int? get rereading => null;

  /// The highest stored score, so the Library can compare trackers.
  double get scoreMax;

  /// The scores the user picks from.
  List<String> scores(TrackerSession? session);

  /// A picked score as stored.
  double scoreValue(String picked, TrackerSession? session);

  /// A stored score as the tracker shows it.
  String displayScore(double score, TrackerSession? session);

  /// Signs in through the tracker's page; null when the user closed it.
  Future<TrackerSession?> signInOnWeb(WebSignInOpener open) =>
      throw UnsupportedError('$name signs in with a password');

  Future<TrackerSession> signInWithPassword(String username, String password) =>
      throw UnsupportedError('$name signs in on its own page');

  /// A new token for [session]; throws [TrackerUnauthorized] when the
  /// tracker refuses, or when it cannot refresh at all.
  Future<TrackerSession> refresh(TrackerSession session) =>
      throw TrackerUnauthorized(name);

  Future<List<TrackerTitle>> search(TrackerSession session, String query);

  /// One title, with the user's entry when it is on their list.
  Future<TrackerTitle> title(TrackerSession session, String remoteId);

  /// Writes [next] to the user's list; [before] is what the tracker had, or
  /// null for a title not on the list yet. Gives back what the tracker
  /// keeps.
  Future<TrackerEntry> save(
    TrackerSession session,
    LocalTrackRecord? before,
    LocalTrackRecord next,
  );

  /// Takes the title off the user's list; one already gone counts as done.
  Future<void> delete(TrackerSession session, LocalTrackRecord record) =>
      throw UnsupportedError('$name cannot remove entries');
}

/// Shared HTTP plumbing for the trackers.
abstract class HttpTracker extends LocalTracker {
  HttpTracker({http.Client? client}) : client = client ?? http.Client();

  final http.Client client;

  /// Sent with every request; some trackers refuse requests without one.
  static const userAgent = 'Kuchie (https://github.com/kuchie-app/Kuchie)';

  Map<String, String> headers(TrackerSession? session, {bool json = false}) => {
    'User-Agent': userAgent,
    'Accept': 'application/json',
    if (json) 'Content-Type': 'application/json',
    if (session != null && session.access.isNotEmpty)
      'Authorization': 'Bearer ${session.access}',
  };

  /// The body as JSON after checking the status: 401 means signed out.
  dynamic decode(http.Response response) {
    check(response);
    if (response.bodyBytes.isEmpty) return null;
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  void check(http.Response response) {
    if (response.statusCode == 401) throw TrackerUnauthorized(name);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw TrackerException(name, errorMessage(response));
    }
  }

  String errorMessage(http.Response response) {
    try {
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (body is Map) {
        for (final key in const [
          'message',
          'reason', // MangaUpdates
          'error_description',
          'error',
        ]) {
          if (body[key] case final String text when text.isNotEmpty) {
            return text;
          }
        }
        if (body['errors'] case [final Map first, ...]) {
          if (first['message'] case final String text) return text;
          if (first['detail'] case final String text) return text;
        }
      }
    } on Object {
      // Not JSON: a page in front of the API, such as Cloudflare's check.
      if (utf8
          .decode(response.bodyBytes, allowMalformed: true)
          .contains('Just a moment')) {
        return 'the site is checking connections, try again later';
      }
    }
    return 'HTTP ${response.statusCode}';
  }
}

/// A random text for OAuth's state and PKCE.
String randomToken([int length = 48, Random? random]) {
  const chars =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
  final r = random ?? Random.secure();
  return String.fromCharCodes(
    List.generate(length, (_) => chars.codeUnitAt(r.nextInt(chars.length))),
  );
}

/// The code a sign-in page sent back, after checking its [state].
String oauthCode(String tracker, Uri back, String state) {
  final code = back.queryParameters['code'];
  if (back.queryParameters['state'] != state || code == null) {
    throw TrackerException(
      tracker,
      back.queryParameters['error_description'] ??
          back.queryParameters['error'] ??
          'sign-in failed',
    );
  }
  return code;
}

/// Epoch milliseconds (as text, "0" when unset) as a date, or null.
DateTime? epochDate(String epoch) {
  final ms = int.tryParse(epoch);
  if (ms == null || ms <= 0) return null;
  return DateTime.fromMillisecondsSinceEpoch(ms);
}

/// A day as the screens' epoch milliseconds ("0" when [day] is null).
String dayEpoch(DateTime? day) => day == null
    ? '0'
    : DateTime(day.year, day.month, day.day).millisecondsSinceEpoch.toString();

/// "2026-03-04" or "2026-03-04T10:00:00Z" as epoch text; "0" when unset.
String isoDateEpoch(String? text) {
  if (text == null || text.isEmpty) return '0';
  final parsed = DateTime.tryParse(text);
  return dayEpoch(parsed?.toLocal());
}

/// Epoch text as YYYY-MM-DD; null when unset.
String? epochIsoDay(String epoch) {
  final day = epochDate(epoch);
  if (day == null) return null;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${day.year}-${two(day.month)}-${two(day.day)}';
}

/// Scores 0–[max] as whole numbers.
List<String> wholeScores(int max) => [for (var i = 0; i <= max; i++) '$i'];

/// Text without HTML or BBCode tags and with common entities decoded, for
/// summaries and titles trackers send marked up.
String plainText(String? text) {
  if (text == null || text.isEmpty) return '';
  return text
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll(RegExp(r'\[/?[a-z_]+(=[^\]]*)?\]', caseSensitive: false), '')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#039;', "'")
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&nbsp;', ' ')
      .trim();
}

/// A GraphQL request's data; a tracker that refuses the token signs out.
mixin GraphQlTracker on HttpTracker {
  Uri get graphQlUrl;

  /// Whether an error message means the token was refused.
  bool refusedToken(String message) {
    final text = message.toLowerCase();
    return text.contains('invalid token') ||
        text.contains('unauthorized') ||
        text.contains('unauthenticated') ||
        text.contains('must be authorized');
  }

  Future<Map<String, dynamic>> graphQl(
    TrackerSession? session,
    String query, [
    Map<String, dynamic> variables = const {},
  ]) async {
    final response = await client.post(
      graphQlUrl,
      headers: headers(session, json: true),
      body: jsonEncode({'query': query, 'variables': variables}),
    );
    Object? body;
    try {
      body = jsonDecode(utf8.decode(response.bodyBytes));
    } on Object {
      body = null;
    }
    final errors = body is Map ? body['errors'] : null;
    if (errors is List && errors.isNotEmpty) {
      final first = errors.first;
      final message = first is Map && first['message'] is String
          ? first['message'] as String
          : 'HTTP ${response.statusCode}';
      if (response.statusCode == 401 || refusedToken(message)) {
        throw TrackerUnauthorized(name);
      }
      throw TrackerException(name, message);
    }
    check(response);
    final data = body is Map ? body['data'] : null;
    return data is Map<String, dynamic> ? data : const {};
  }
}
