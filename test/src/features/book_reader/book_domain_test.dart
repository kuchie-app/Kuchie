import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/constants/enum.dart';
import 'package:kuchie/src/features/book_reader/domain/book_look.dart';
import 'package:kuchie/src/features/book_reader/domain/book_progress.dart';
import 'package:kuchie/src/features/book_reader/domain/book_spot.dart';
import 'package:kuchie/src/features/book_reader/presentation/book_search.dart';
import 'package:kuchie/src/features/book_reader/presentation/widgets/book_web_view.dart';

BookSpot _at(int percent) => BookSpot(place: 'p$percent', percent: percent);

class _Page implements BookPage {
  final calls = <(String, List<Object?>)>[];

  @override
  void call(String method, [List<Object?> arguments = const []]) =>
      calls.add((method, arguments));
}

void main() {
  group('the place in a book', () {
    late List<int> saved;
    late bool private;

    BookProgress progress({bool read = false}) => BookProgress(
      save: (spot) async => saved.add(spot.percent),
      isPrivate: () => private,
      read: read,
    );

    setUp(() {
      saved = [];
      private = false;
    });

    test('is saved once it settles', () {
      fakeAsync((async) {
        final book = progress()..visit(_at(10));
        book.visit(_at(11));
        async.elapse(const Duration(seconds: 1));
        book.visit(_at(12));
        async.elapse(const Duration(seconds: 1));
        expect(saved, isEmpty);
        async.elapse(const Duration(seconds: 1));
        expect(saved, [12]);
      });
    });

    test('is not saved for only opening the book', () async {
      final book = progress()..visit(_at(10));
      await book.close();
      expect(saved, isEmpty);
    });

    test('is saved when the book closes, and not after', () async {
      final book = progress()
        ..visit(_at(10))
        ..visit(_at(20));
      await book.close();
      book.visit(_at(30));
      await book.close();
      expect(saved, [20]);
    });

    test('is saved at once at the end', () {
      fakeAsync((async) {
        progress()
          ..visit(_at(90))
          ..visit(_at(99));
        async.flushMicrotasks();
        expect(saved, [99]);
      });
    });

    test('of a text that fits on the screen is its end, after a moment', () {
      fakeAsync((async) {
        progress().visit(_at(100));
        async.elapse(const Duration(seconds: 1));
        expect(saved, isEmpty);
        async.elapse(const Duration(seconds: 1));
        expect(saved, [100]);
      });
      saved.clear();
      fakeAsync((async) {
        final book = progress()..visit(_at(100));
        unawaited(book.close());
        async.elapse(const Duration(seconds: 5));
        expect(saved, isEmpty, reason: 'opened and closed again');
        progress(read: true).visit(_at(100));
        async.elapse(const Duration(seconds: 5));
        expect(saved, isEmpty, reason: 'already read');
      });
    });

    test('is never saved in incognito', () async {
      private = true;
      final book = progress()
        ..visit(_at(10))
        ..visit(_at(100));
      await book.close();
      expect(saved, isEmpty);
    });

    test('is tried again after a failed save', () async {
      var fails = true;
      final book =
          BookProgress(
              save: (spot) async {
                if (fails) throw StateError('disk full');
                saved.add(spot.percent);
              },
              isPrivate: () => false,
              read: false,
            )
            ..visit(_at(10))
            ..visit(_at(20));
      await book.flush();
      fails = false;
      await book.close();
      expect(saved, [20]);
    });
  });

  test('a message from the page can miss anything', () {
    final spot = BookSpot.fromJson(const {'percent': 140.7});
    expect(spot.percent, 100);
    expect(spot.place, '');
    expect(spot.finished, isTrue);
    expect(spot.mark, isNull);
  });

  test('contents become lines, each at its depth', () {
    expect(
      bookChaptersFrom([
        {
          'label': 'One',
          'href': 'one.html',
          'items': [
            {'label': 'One and a half', 'href': 'one.html#half'},
            {'label': '', 'href': 'empty'},
          ],
        },
        {'label': 'Two'},
        'broken',
      ]),
      [
        (label: 'One', href: 'one.html', depth: 0),
        (label: 'One and a half', href: 'one.html#half', depth: 1),
        (label: 'Two', href: null, depth: 0),
      ],
    );
    expect(bookChaptersFrom(null), isEmpty);
  });

  test('a look is sent as the page takes it', () {
    BookLook look(BookPaper paper) => BookLook(
      fontSize: 19,
      font: BookFont.serif,
      spacing: BookSpacing.wide,
      paper: paper,
      scroll: false,
      animated: true,
    );
    expect(look(BookPaper.sepia).toJson(), {
      'fontSize': 19,
      'font': 'serif',
      'lineHeight': 1.8,
      'colors': {
        'background': '#f5ecd9',
        'text': '#43351f',
        'link': '#7c4a03',
        'own': false,
        'dark': false,
      },
      'scroll': false,
      'animated': true,
    });
    expect((look(BookPaper.white).toJson()['colors']! as Map)['own'], isTrue);
    expect(look(BookPaper.white), look(BookPaper.white));
    expect(look(BookPaper.white), isNot(look(BookPaper.black)));
  });

  group('a search', () {
    Map<String, Object?> found(int id, String place) => {
      'id': id,
      'chapter': 'One',
      'items': [
        {'place': place, 'pre': 'a ', 'match': 'word', 'post': ' b'},
      ],
    };

    test('waits for the typing to end, and drops older answers', () {
      fakeAsync((async) {
        final page = _Page();
        final search = BookSearch()..start(page, 'wo');
        async.elapse(const Duration(milliseconds: 100));
        search.start(page, 'word');
        async.elapse(const Duration(seconds: 1));
        final asked = [
          for (final (method, arguments) in page.calls)
            if (method == 'search') arguments,
        ];
        expect(asked, hasLength(1));
        final [id as int, query] = asked.single;
        expect(query, 'word');
        search
          ..found(found(id - 1, 'old'))
          ..found(found(id, 'new'));
        expect([for (final match in search.results) match.place], ['new']);
        search.done({'id': id - 1});
        expect(search.running, isTrue);
        search.done({'id': id});
        expect(search.running, isFalse);
        search.dispose();
      });
    });

    test('needs two letters, or one Chinese character', () {
      final search = BookSearch()..start(_Page(), 'a');
      expect(search.running, isFalse);
      search.start(_Page(), '猫');
      expect(search.running, isTrue);
      search.dispose();
    });
  });
}
