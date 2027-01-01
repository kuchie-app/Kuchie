// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'book_spot.dart';

/// Decides when the place in a book is saved, by the same rules as the page
/// of a comic: a moment after it settles, at once at the end, and never just
/// for opening the book.
class BookProgress {
  BookProgress({
    required this.save,
    required this.isPrivate,
    required this.read,
    this.settle = const Duration(seconds: 2),
  });

  final Future<void> Function(BookSpot spot) save;

  /// Incognito keeps nothing.
  final bool Function() isPrivate;

  /// Whether the book was finished before.
  final bool read;

  final Duration settle;

  BookSpot? _opened;
  BookSpot? _unsaved;
  Timer? _timer;
  bool _moved = false;
  bool _closed = false;
  Future<void> _saving = Future.value();

  /// The book shows [spot]; the first one is only where it was left.
  void visit(BookSpot spot) {
    if (_closed || spot.place.isEmpty) return;
    final opened = _opened ??= spot;
    if (spot.place != opened.place) _moved = true;
    if (!_moved) {
      // One that fits on the screen can't be moved in, so staying on it
      // finishes it.
      if (spot.finished && !read) _saveSoon(spot);
      return;
    }
    _saveSoon(spot);
    if (spot.finished) _saveNow();
  }

  void _saveSoon(BookSpot spot) {
    if (isPrivate()) return;
    _unsaved = spot;
    _timer?.cancel();
    _timer = Timer(settle, _saveNow);
  }

  void _saveNow() {
    _timer?.cancel();
    final spot = _unsaved;
    _unsaved = null;
    if (spot == null || isPrivate()) return;
    _saving = _saving.then((_) => save(spot)).catchError((Object _) {
      // Leaving the book tries once more.
      if (!_closed) _unsaved ??= spot;
    });
  }

  /// Saves what isn't saved yet; done once every write is.
  Future<void> flush() {
    // Opened and closed again leaves a short book unread.
    if (_moved) _saveNow();
    return _saving;
  }

  Future<void> close() {
    final saved = flush();
    _closed = true;
    _timer?.cancel();
    return saved;
  }
}
