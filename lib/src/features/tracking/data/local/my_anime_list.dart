// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

/// Kuchie's own MyAnimeList app (type "other": PKCE, no secret), so the id
/// is public.
const kMalClientId = String.fromEnvironment(
  'MAL_CLIENT_ID',
  defaultValue: '39b6c34fdea65fd86515e56ff158c0f2',
);

/// Must match the redirect registered for [kMalClientId] exactly.
const kMalRedirect = 'kuchie://tracking/myanimelist';

/// The token MAL gave after signing in.
class MalTokens {
  const MalTokens({
    required this.access,
    required this.refresh,
    required this.expiresAt,
  });

  factory MalTokens.fromJson(Map<String, dynamic> json) => MalTokens(
    access: json['access'] as String,
    refresh: json['refresh'] as String,
    expiresAt: DateTime.fromMillisecondsSinceEpoch(json['expiresAt'] as int),
  );

  final String access;
  final String refresh;
  final DateTime expiresAt;

  Map<String, dynamic> toJson() => {
    'access': access,
    'refresh': refresh,
    'expiresAt': expiresAt.millisecondsSinceEpoch,
  };
}

/// The user's entry for a title on their MAL list.
class MalListStatus {
  const MalListStatus({
    required this.status,
    this.rereading = false,
    this.score = 0,
    this.chaptersRead = 0,
    this.startDate,
    this.finishDate,
  });

  factory MalListStatus.fromJson(Map<String, dynamic> json) => MalListStatus(
    status: json['status'] as String? ?? 'reading',
    rereading: json['is_rereading'] as bool? ?? false,
    score: (json['score'] as num?)?.toInt() ?? 0,
    chaptersRead: (json['num_chapters_read'] as num?)?.toInt() ?? 0,
    startDate: json['start_date'] as String?,
    finishDate: json['finish_date'] as String?,
  );

  /// reading, completed, on_hold, dropped or plan_to_read.
  final String status;
  final bool rereading;
  final int score;
  final int chaptersRead;

  /// YYYY-MM-DD, or null when unset.
  final String? startDate;
  final String? finishDate;
}

/// A title as MAL lists it.
class MalManga {
  const MalManga({
    required this.id,
    required this.title,
    this.synopsis = '',
    this.chapters = 0,
    this.cover = '',
    this.status = '',
    this.mediaType = '',
    this.listStatus,
  });

  factory MalManga.fromJson(Map<String, dynamic> json) {
    final picture = json['main_picture'] as Map<String, dynamic>?;
    final listStatus = json['my_list_status'] as Map<String, dynamic>?;
    return MalManga(
      id: (json['id'] as num).toInt(),
      title: json['title'] as String? ?? '',
      synopsis: json['synopsis'] as String? ?? '',
      chapters: (json['num_chapters'] as num?)?.toInt() ?? 0,
      cover:
          picture?['large'] as String? ?? picture?['medium'] as String? ?? '',
      status: json['status'] as String? ?? '',
      mediaType: json['media_type'] as String? ?? '',
      listStatus: listStatus == null
          ? null
          : MalListStatus.fromJson(listStatus),
    );
  }

  final int id;
  final String title;
  final String synopsis;

  /// 0 while MAL does not know the count yet.
  final int chapters;
  final String cover;
  final String status;
  final String mediaType;

  /// Null when the title is not on the user's list.
  final MalListStatus? listStatus;

  String get url => 'https://myanimelist.net/manga/$id';
}

/// MAL refused the token: it expired or was revoked.
class MalUnauthorized implements Exception {
  const MalUnauthorized();

  @override
  String toString() => 'MyAnimeList: please log in again';
}

class MalException implements Exception {
  const MalException(this.message);
  final String message;

  @override
  String toString() => 'MyAnimeList: $message';
}

/// MyAnimeList's API v2, as Kuchie's own app.
class MyAnimeListApi {
  MyAnimeListApi({http.Client? client, this.clientId = kMalClientId})
    : _client = client ?? http.Client();

  final http.Client _client;
  final String clientId;

  static const _auth = 'https://myanimelist.net/v1/oauth2';
  static const _api = 'https://api.myanimelist.net/v2';

  /// A PKCE verifier: MAL takes 43–128 unreserved characters, compared
  /// as-is (plain), so it doubles as the challenge.
  static String newVerifier([Random? random]) {
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final r = random ?? Random.secure();
    return String.fromCharCodes(
      List.generate(96, (_) => chars.codeUnitAt(r.nextInt(chars.length))),
    );
  }

  Uri authorizeUrl({required String verifier, required String state}) =>
      Uri.parse('$_auth/authorize').replace(
        queryParameters: {
          'response_type': 'code',
          'client_id': clientId,
          'code_challenge': verifier,
          'code_challenge_method': 'plain',
          'state': state,
          'redirect_uri': kMalRedirect,
        },
      );

  Future<MalTokens> exchangeCode({
    required String code,
    required String verifier,
  }) => _token({
    'client_id': clientId,
    'grant_type': 'authorization_code',
    'code': code,
    'code_verifier': verifier,
    'redirect_uri': kMalRedirect,
  });

  Future<MalTokens> refresh(String refreshToken) => _token({
    'client_id': clientId,
    'grant_type': 'refresh_token',
    'refresh_token': refreshToken,
  });

  Future<MalTokens> _token(Map<String, String> form) async {
    final response = await _client.post(Uri.parse('$_auth/token'), body: form);
    if (response.statusCode == 400 || response.statusCode == 401) {
      throw const MalUnauthorized();
    }
    final json = _json(response);
    return MalTokens(
      access: json['access_token'] as String,
      refresh: json['refresh_token'] as String,
      expiresAt: DateTime.now().add(
        Duration(seconds: (json['expires_in'] as num?)?.toInt() ?? 3600),
      ),
    );
  }

  /// Titles for [query]; `id:123` looks one up by its MAL id.
  Future<List<MalManga>> search(String token, String query) async {
    final text = query.trim();
    final byId = RegExp(r'^id:\s*(\d+)$').firstMatch(text);
    if (byId != null) {
      return [await manga(token, int.parse(byId.group(1)!))];
    }
    // MAL answers 400 outside 3–64 characters.
    if (text.length < 3) return const [];
    final q = text.length > 64 ? text.substring(0, 64) : text;
    final json = await _get(token, '/manga', {
      'q': q,
      'limit': '20',
      'nsfw': 'true',
      'fields': 'id,title,synopsis,num_chapters,main_picture,status,media_type',
    });
    return [
      for (final item in json['data'] as List? ?? const [])
        MalManga.fromJson((item as Map)['node'] as Map<String, dynamic>),
    ];
  }

  /// One title with the user's list entry, if any.
  Future<MalManga> manga(String token, int id) async => MalManga.fromJson(
    await _get(token, '/manga/$id', {
      'fields':
          'id,title,synopsis,num_chapters,main_picture,status,media_type,'
          'my_list_status{start_date,finish_date}',
    }),
  );

  /// Writes the user's entry; dates are YYYY-MM-DD and are only sent when
  /// set, since MAL cannot clear one.
  Future<MalListStatus> updateStatus(
    String token,
    int id, {
    String? status,
    bool? rereading,
    int? score,
    int? chaptersRead,
    String? startDate,
    String? finishDate,
  }) async {
    final response = await _client.patch(
      Uri.parse('$_api/manga/$id/my_list_status'),
      headers: _headers(token),
      body: {
        'status': ?status,
        if (rereading != null) 'is_rereading': '$rereading',
        if (score != null) 'score': '$score',
        if (chaptersRead != null) 'num_chapters_read': '$chaptersRead',
        if (startDate != null && startDate.isNotEmpty) 'start_date': startDate,
        if (finishDate != null && finishDate.isNotEmpty)
          'finish_date': finishDate,
      },
    );
    return MalListStatus.fromJson(_json(response));
  }

  /// Takes the title off the user's list; one already gone counts as done.
  Future<void> deleteStatus(String token, int id) async {
    final response = await _client.delete(
      Uri.parse('$_api/manga/$id/my_list_status'),
      headers: _headers(token),
    );
    if (response.statusCode == 404) return;
    _check(response);
  }

  Future<Map<String, dynamic>> _get(
    String token,
    String path,
    Map<String, String> query,
  ) async => _json(
    await _client.get(
      Uri.parse('$_api$path').replace(queryParameters: query),
      headers: _headers(token),
    ),
  );

  Map<String, String> _headers(String token) => {
    'Authorization': 'Bearer $token',
  };

  void _check(http.Response response) {
    if (response.statusCode == 401) throw const MalUnauthorized();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      var message = 'HTTP ${response.statusCode}';
      try {
        final body = jsonDecode(response.body);
        if (body is Map && body['message'] is String) {
          message = body['message'] as String;
        } else if (body is Map && body['error'] is String) {
          message = body['error'] as String;
        }
      } on Object {
        // Keep the status code.
      }
      throw MalException(message);
    }
  }

  Map<String, dynamic> _json(http.Response response) {
    _check(response);
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    return body is Map<String, dynamic> ? body : const {};
  }
}
