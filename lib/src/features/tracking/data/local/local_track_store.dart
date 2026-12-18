// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../auth/data/secure_credentials_provider.dart';
import '../../../local_collection/data/local_library_bridge.dart';
import '../graphql/__generated__/query.graphql.dart';

/// A series' entry on a tracker, kept on this iPhone in Local mode. Dates
/// are epoch milliseconds as text, "0" when unset, as the Tracking screens
/// read them.
class LocalTrackRecord {
  const LocalTrackRecord({
    required this.mangaId,
    required this.trackerId,
    required this.remoteId,
    required this.title,
    required this.remoteUrl,
    this.status = 0,
    this.lastChapterRead = 0,
    this.totalChapters = 0,
    this.score = 0,
    this.startDate = '0',
    this.finishDate = '0',
    this.libraryId = '',
    this.private = false,
  });

  factory LocalTrackRecord.fromJson(Map<String, dynamic> json) =>
      LocalTrackRecord(
        mangaId: json['mangaId'] as int,
        trackerId: json['trackerId'] as int,
        remoteId: json['remoteId'] as String,
        title: json['title'] as String? ?? '',
        remoteUrl: json['remoteUrl'] as String? ?? '',
        status: json['status'] as int? ?? 0,
        lastChapterRead: (json['lastChapterRead'] as num?)?.toDouble() ?? 0,
        totalChapters: json['totalChapters'] as int? ?? 0,
        score: (json['score'] as num?)?.toDouble() ?? 0,
        startDate: json['startDate'] as String? ?? '0',
        finishDate: json['finishDate'] as String? ?? '0',
        libraryId: json['libraryId'] as String? ?? '',
        private: json['private'] as bool? ?? false,
      );

  final int mangaId;
  final int trackerId;
  final String remoteId;
  final String title;
  final String remoteUrl;
  final int status;
  final double lastChapterRead;
  final int totalChapters;
  final double score;
  final String startDate;
  final String finishDate;

  /// The entry's own id on the tracker's list, for trackers that change an
  /// entry by it (AniList, Kitsu, Shikimori); empty when not known.
  final String libraryId;

  /// Hidden from others on the tracker, where it allows that.
  final bool private;

  /// Stable, so the screens find the record again after a restart.
  int get id => localTrackRecordId(mangaId, trackerId);

  LocalTrackRecord copyWith({
    int? mangaId,
    String? remoteId,
    String? title,
    String? remoteUrl,
    int? status,
    double? lastChapterRead,
    int? totalChapters,
    double? score,
    String? startDate,
    String? finishDate,
    String? libraryId,
    bool? private,
  }) => LocalTrackRecord(
    mangaId: mangaId ?? this.mangaId,
    trackerId: trackerId,
    remoteId: remoteId ?? this.remoteId,
    title: title ?? this.title,
    remoteUrl: remoteUrl ?? this.remoteUrl,
    status: status ?? this.status,
    lastChapterRead: lastChapterRead ?? this.lastChapterRead,
    totalChapters: totalChapters ?? this.totalChapters,
    score: score ?? this.score,
    startDate: startDate ?? this.startDate,
    finishDate: finishDate ?? this.finishDate,
    libraryId: libraryId ?? this.libraryId,
    private: private ?? this.private,
  );

  Map<String, dynamic> toJson() => {
    'mangaId': mangaId,
    'trackerId': trackerId,
    'remoteId': remoteId,
    'title': title,
    'remoteUrl': remoteUrl,
    'status': status,
    'lastChapterRead': lastChapterRead,
    'totalChapters': totalChapters,
    'score': score,
    'startDate': startDate,
    'finishDate': finishDate,
    if (libraryId.isNotEmpty) 'libraryId': libraryId,
    if (private) 'private': true,
  };

  /// [displayScore] is the score as the tracker shows it.
  Fragment$TrackRecordDto toDto({String? displayScore}) =>
      Fragment$TrackRecordDto(
        id: id,
        trackerId: trackerId,
        remoteId: remoteId,
        title: title,
        remoteUrl: remoteUrl,
        status: status,
        lastChapterRead: lastChapterRead,
        totalChapters: totalChapters,
        score: score,
        displayScore: displayScore ?? score.toInt().toString(),
        startDate: startDate,
        finishDate: finishDate,
        private: private,
      );

  /// The fields the Library reads (tracker filter, status grouping).
  Map<String, dynamic> toMangaNode() => {
    '__typename': 'TrackRecordType',
    'id': id,
    'trackerId': trackerId,
    'remoteId': remoteId,
    'status': status,
    'score': score,
    'title': title,
  };
}

int localTrackRecordId(int mangaId, int trackerId) =>
    localLibraryId('track:$mangaId:$trackerId');

/// Where sign-in tokens live: the keychain on iPhone, a map in tests.
abstract class TrackTokenVault {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class SecureTrackTokenVault implements TrackTokenVault {
  const SecureTrackTokenVault([this._storage = kSecureStorage]);
  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Kuchie's own track records (in preferences) and tracker tokens (in the
/// keychain). Loaded once, then read synchronously by the Library.
///
/// Local mode keeps [instance]; each server has its own records
/// ([forServer]), as its series ids are its own. Sign-ins are shared.
class LocalTrackStore {
  LocalTrackStore({
    TrackTokenVault vault = const SecureTrackTokenVault(),
    String recordsKey = _localRecordsKey,
    LocalTrackStore? signIns,
  }) : _vault = vault,
       _recordsKey = recordsKey,
       _signIns = signIns;

  static final instance = LocalTrackStore();

  static final _servers = <int, LocalTrackStore>{};

  /// The records Kuchie keeps for the series of server [serverId], with the
  /// sign-ins of [instance].
  static LocalTrackStore forServer(int serverId) => _servers.putIfAbsent(
    serverId,
    () => LocalTrackStore(
      recordsKey: 'server.tracking.records.$serverId',
      signIns: instance,
    ),
  );

  static const _localRecordsKey = 'local.tracking.records';
  final String _recordsKey;
  final LocalTrackStore? _signIns;
  static String _tokenKey(int trackerId) => 'local.tracking.token.$trackerId';
  static String _expiredKey(int trackerId) =>
      'local.tracking.expired.$trackerId';

  final TrackTokenVault _vault;
  final _records = <int, LocalTrackRecord>{};
  final _tokens = <int, String?>{};
  Future<void>? _loading;

  bool get loaded => _loading != null;

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_recordsKey);
    if (raw == null) return;
    try {
      for (final item in jsonDecode(raw) as List) {
        final record = LocalTrackRecord.fromJson(item as Map<String, dynamic>);
        _records[record.id] = record;
      }
    } on Object {
      // A damaged list starts empty rather than blocking the Library.
    }
  }

  /// Drops what was read, for tests.
  void reset() {
    _records.clear();
    _tokens.clear();
    _loading = null;
  }

  List<LocalTrackRecord> recordsFor(int mangaId) => [
    for (final record in _records.values)
      if (record.mangaId == mangaId) record,
  ]..sort((a, b) => a.trackerId.compareTo(b.trackerId));

  LocalTrackRecord? record(int recordId) => _records[recordId];

  Future<void> put(LocalTrackRecord record) async {
    _records[record.id] = record;
    await _save();
  }

  Future<void> remove(int recordId) async {
    if (_records.remove(recordId) != null) await _save();
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _recordsKey,
      jsonEncode([for (final record in _records.values) record.toJson()]),
    );
  }

  Future<String?> token(int trackerId) async {
    if (_signIns case final signIns?) return signIns.token(trackerId);
    if (_tokens.containsKey(trackerId)) return _tokens[trackerId];
    final value = await _vault.read(_tokenKey(trackerId));
    return _tokens[trackerId] = value;
  }

  Future<void> setToken(int trackerId, String? value) async {
    if (_signIns case final signIns?) return signIns.setToken(trackerId, value);
    _tokens[trackerId] = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_expiredKey(trackerId));
    if (value == null) {
      await _vault.delete(_tokenKey(trackerId));
    } else {
      await _vault.write(_tokenKey(trackerId), value);
    }
  }

  /// Signed in, but the token can no longer be refreshed: the tile asks to
  /// log in again.
  Future<bool> expired(int trackerId) async =>
      await _signIns?.expired(trackerId) ??
      (await SharedPreferences.getInstance()).getBool(_expiredKey(trackerId)) ??
      false;

  Future<void> markExpired(int trackerId) async {
    if (_signIns case final signIns?) return signIns.markExpired(trackerId);
    await (await SharedPreferences.getInstance()).setBool(
      _expiredKey(trackerId),
      true,
    );
  }
}
