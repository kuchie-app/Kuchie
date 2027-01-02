// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'widgets/book_web_view.dart';

/// Words found in a book, with some of the text around them.
typedef BookMatch = ({
  String chapter,
  String place,
  String before,
  String match,
  String after,
});

/// A search through the open book. It stays while the reader is open, so
/// going back to the results is instant.
class BookSearch extends ChangeNotifier {
  int _id = 0;
  Timer? _wait;

  String query = '';
  bool running = false;
  final results = <BookMatch>[];

  /// One letter finds everything, one Chinese or Japanese character a word.
  static bool _enough(String text) =>
      text.runes.length > 1 || (text.runes.firstOrNull ?? 0) >= 0x2E80;

  void start(BookPage? page, String text) {
    final wanted = text.trim();
    if (wanted == query) return;
    query = wanted;
    _wait?.cancel();
    _id++;
    results.clear();
    page?.call('stopSearch');
    running = page != null && _enough(wanted);
    notifyListeners();
    if (!running) return;
    final id = _id;
    _wait = Timer(
      const Duration(milliseconds: 300),
      () => page!.call('search', [id, wanted]),
    );
  }

  void found(Object? data) {
    if (data is! Map || data['id'] != _id) return;
    final chapter = '${data['chapter'] ?? ''}';
    results.addAll([
      for (final item in data['items'] as List? ?? const [])
        if (item is Map && item['place'] is String)
          (
            chapter: chapter,
            place: item['place'] as String,
            before: '${item['pre'] ?? ''}',
            match: '${item['match'] ?? ''}',
            after: '${item['post'] ?? ''}',
          ),
    ]);
    notifyListeners();
  }

  void done(Object? data) {
    if (data is! Map || data['id'] != _id) return;
    running = false;
    notifyListeners();
  }

  /// The page is gone, and its search with it.
  void stopped() {
    if (!running) return;
    _wait?.cancel();
    query = '';
    running = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }
}
