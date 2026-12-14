// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/settings/presentation/settings/settings_window.dart';
import 'package:kuchie/src/routes/router_config.dart';
import 'package:material_ui/material_ui.dart';

/// A page opened from a settings page (Translation › Google Cloud › Set up)
/// goes on the settings window's own navigator, on top of that page. On the
/// Quick Open navigator it opened unseen behind the window.
void main() {
  testWidgets('settings pages open on the window\'s navigator', (tester) async {
    late BuildContext inside;
    late BuildContext outside;
    final window = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            outside = context;
            return SettingsWindowScope(
              child: Navigator(
                key: window,
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (context) {
                    inside = context;
                    return const Text('Translation');
                  },
                ),
              ),
            );
          },
        ),
      ),
    );
    expect(detailNavigator(inside), same(window.currentState));
    expect(detailNavigator(outside), isNot(same(window.currentState)));

    unawaited(
      openDetailOnce(
        inside,
        'google-cloud',
        () => MaterialPageRoute<void>(builder: (_) => const Text('Google')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Google'), findsOneWidget);
    window.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('Translation'), findsOneWidget);
  });
}
