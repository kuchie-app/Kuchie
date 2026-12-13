// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_toolbar.dart';

void main() {
  test('a menu row carries its second line and an inline section', () {
    final chapter = AppleGlassToolbarMenuItem(
      id: 'chapter-1',
      title: 'Chapter 1',
      subtitle: 'Page: 2',
      symbol: 'circle',
      fallbackIcon: FluentIcons.circle_24_regular,
      selected: true,
      onSelected: () {},
    );
    final section = AppleGlassToolbarMenuItem(
      id: 'near',
      title: '',
      symbol: '',
      fallbackIcon: FluentIcons.list_24_regular,
      inline: true,
      children: [chapter],
    );
    final native = section.toNative();
    expect(native['inline'], isTrue);
    final row = (native['children']! as List).single as Map;
    expect(row['subtitle'], 'Page: 2');
    expect(row['selected'], isTrue);
    expect(row.containsKey('inline'), isFalse);
  });
}
