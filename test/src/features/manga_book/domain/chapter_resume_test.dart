import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_resume.dart';

void main() {
  int? resume({bool isRead = false, int page = 0, int count = 10}) =>
      chapterResumePage(isRead: isRead, lastPageRead: page, pageCount: count);

  test('a chapter not started has no page', () {
    expect(resume(), isNull);
    expect(resume(isRead: true), isNull);
  });

  test('an unread chapter shows and resumes at its page', () {
    expect(resume(page: 3), 3);
  });

  test('a read chapter shows the page of a re-read', () {
    expect(resume(isRead: true, page: 3), 3);
  });

  test('a read chapter finished again shows no page', () {
    expect(resume(isRead: true, page: 9), isNull);
  });

  test('without a page count the saved page still shows', () {
    expect(resume(isRead: true, page: 3, count: 0), 3);
  });
}
