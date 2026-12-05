// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/extensions/custom_extensions.dart';
import 'package:kuchie/src/utils/misc/toast/toast.dart';
import 'package:material_ui/material_ui.dart';

Future<Toast> _pumpToastHost(WidgetTester tester) async {
  late BuildContext hostContext;
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) {
            hostContext = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    ),
  );
  return Toast(hostContext);
}

void main() {
  testWidgets('permission denial explains the account restriction', (
    tester,
  ) async {
    final toast = await _pumpToastHost(tester);
    toast.showError(
      'Exception while fetching data (/download) : Forbidden\r\n'
      'server.ForbiddenException: Forbidden',
    );
    await tester.pump();
    expect(
      find.text('Your account does not have permission for this action.'),
      findsOneWidget,
    );
    expect(find.textContaining('ForbiddenException'), findsNothing);
    toast.close();
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a server out of reach is named as such', (tester) async {
    final toast = await _pumpToastHost(tester);
    toast.showServerError(
      OperationMessageException(
        OperationException(
          linkException: ServerException(
            originalException: const SocketException('Connection refused'),
            parsedResponse: null,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Needs a connection to the server'), findsOneWidget);
    expect(find.text('Something went wrong'), findsNothing);
    toast.close();
    await tester.pump(const Duration(seconds: 5));

    toast.showServerError(Exception('Category is full'));
    await tester.pump();
    expect(find.text('Exception: Category is full'), findsOneWidget);
    toast.close();
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a toast on a phone stays clear of the tab bar', (tester) async {
    tester.view
      ..physicalSize = const Size(402, 874)
      ..devicePixelRatio = 1
      ..viewPadding = const FakeViewPadding(bottom: 34);
    addTearDown(tester.view.reset);
    final toast = await _pumpToastHost(tester);
    toast.show('Queued');
    await tester.pump();
    // Without Liquid Glass the tab bar is 80 points above the home indicator.
    expect(
      tester.getBottomLeft(find.byType(ToastWidget)).dy,
      lessThanOrEqualTo(874 - 34 - 80),
    );
    toast.close();
    await tester.pump(const Duration(seconds: 5));
  });
}
