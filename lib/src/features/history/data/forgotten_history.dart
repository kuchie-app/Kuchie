// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// What was taken off a server's History. The server has no way to forget a
/// read time without also losing the chapter's read state and page, so these
/// reads are left out on this device and the progress stays.
class ForgottenHistory {
  ForgottenHistory(this._preferences, String serverUrl)
    : _key = 'history.forgotten.$serverUrl' {
    final saved = _preferences.getString(_key);
    if (saved == null) return;
    for (final span in jsonDecode(saved) as List) {
      final [from as int, to as int, manga as int?] = span as List;
      _spans.add((from: from, to: to, manga: manga));
    }
  }

  final SharedPreferences _preferences;
  final String _key;

  /// Reads from [from] up to [to] in milliseconds, of one series or of all.
  final _spans = <({int from, int to, int? manga})>[];

  bool covers(int mangaId, DateTime? readAt) {
    if (readAt == null) return false;
    final at = readAt.millisecondsSinceEpoch;
    return _spans.any(
      (span) =>
          (span.manga == null || span.manga == mangaId) &&
          at >= span.from &&
          at <= span.to,
    );
  }

  /// Forgets what was read since [since], or ever, up to now. [mangaIds]
  /// keeps it to those series.
  Future<void> forget({DateTime? since, Iterable<int>? mangaIds}) async {
    final from = since?.millisecondsSinceEpoch ?? 0;
    final to = DateTime.now().millisecondsSinceEpoch;
    for (final manga in mangaIds?.toSet() ?? const <int?>{null}) {
      // A newer span takes the place of those inside it.
      _spans
        ..removeWhere(
          (span) => (manga == null || span.manga == manga) && span.from >= from,
        )
        ..add((from: from, to: to, manga: manga));
    }
    await _preferences.setString(
      _key,
      jsonEncode([
        for (final span in _spans) [span.from, span.to, span.manga],
      ]),
    );
  }
}
