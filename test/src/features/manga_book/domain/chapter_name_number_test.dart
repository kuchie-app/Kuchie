// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_name_number.dart';

void main() {
  const numbers = <String, double?>{
    'Chapter 13': 13,
    'chapter 013': 13,
    'Ch. 13.5': 13.5,
    'Ch.13,5': 13.5,
    'Chapter-13': 13,
    'Chapter 1,044': 1044,
    'Chapter 13: 3 Days Later': 13,
    'Chapter 13 - 3 Days Later': 13,
    'Chapter 13 [END]': 13,
    'Chapter 13v2': 13,
    'Chapter 0': 0,
    '#13': 13,
    '13': 13,
    '13 - Title': 13,
    '13. Title': 13,
    '13화': 13,
    '第13話': 13,
    '第１３話 旅立ち': 13,
    '第13.5话': 13.5,
    '제13화': 13,
    'Bab 13': 13,
    'Capítulo 13': 13,
    'Chapitre 13': 13,
    'Глава 13': 13,
    'Chương 13': 13,
    'ตอนที่ 13': 13,
    '13. Bölüm': 13,
    // Volumes and seasons are not the chapter.
    'Vol.2 Ch.13': 13,
    'Vol. 02 Chapter 13.5: Title': 13.5,
    'v02c013': 13,
    'Volume 2 - 13': 13,
    'Season 2 Chapter 5': 5,
    'S2 Ep. 5': 5,
    '[S2] 5': 5,
    '第2巻 第13話': 13,
    '시즌2 13화': 13,
    'Том 2 Глава 13': 13,
    'Vol.2': null,
    'Season 2': null,
    '第2巻': null,
    // Parts are chapters of their own.
    'Chapter 13 Part 2': 13.2,
    'Chapter 13 (2)': 13.2,
    'Chapter 13b': 13.2,
    'Chapter 13-14': null,
    '第13話 前編': null,
    // Extras have a count of their own.
    'Extra 1': null,
    'Extra Chapter 1': null,
    'Side Story Ch. 2': null,
    '番外編 第1話': null,
    'Chapter 13 Extra': null,
    'Chapter 13.5 Omake 2': null,
    'Chapter 13: A Special Day': 13,
    // No number that is the chapter's.
    '': null,
    'Oneshot': null,
    'Chapter One': null,
    'Chapter -1': null,
    '3 Days Later': null,
    'Notice 2': null,
    'Epoch 5': null,
    '2026-12-01': null,
    '01.12.2026': null,
    '2nd Season': null,
  };
  for (final MapEntry(key: name, value: number) in numbers.entries) {
    test('"$name" is ${number ?? 'not numbered'}', () {
      expect(chapterNumberInName(name), number);
    });
  }
}
