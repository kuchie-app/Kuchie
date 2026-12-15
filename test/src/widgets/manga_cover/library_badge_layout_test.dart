// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/enum.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/widgets/manga_cover/providers/manga_cover_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('the sources badge leads an order saved without it', () async {
    SharedPreferences.setMockInitialValues({
      'badgeOrder': [
        for (final badge in LibraryBadge.values.reversed)
          if (badge != LibraryBadge.sources) badge.id,
      ],
    });
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    expect(
      [
        for (final placement in container.read(libraryBadgeLayoutProvider))
          placement.badge,
      ],
      [
        LibraryBadge.sources,
        for (final badge in LibraryBadge.values.reversed)
          if (badge != LibraryBadge.sources) badge,
      ],
    );
  });
}
