// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/global_providers/package_info.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/launch_url_in_web.dart';
import 'package:kuchie/src/widgets/in_app_web_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  testWidgets('WebView stays in the app until the browser action is tapped', (
    tester,
  ) async {
    const initialPage = 'https://source.example/series';
    const landedPage = 'https://source.example/series/chapter';
    const viewType = 'kuchie/in_app_web_view';
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger = tester.binding.defaultBinaryMessenger;
    final launches = <String>[];
    final nativeUrls = <String>[];
    Map<Object?, Object?>? creation;
    String? viewChannel;
    messenger.setMockMethodCallHandler(launcher, (call) async {
      launches.add((call.arguments as Map)['url'] as String);
      return true;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
      call,
    ) async {
      if (call.method != 'create') return null;
      final arguments = call.arguments as Map;
      expect(arguments['viewType'], viewType);
      final parameters =
          const StandardMessageCodec().decodeMessage(
                ByteData.sublistView(arguments['params'] as Uint8List),
              )
              as Map;
      nativeUrls.add(parameters['url'] as String);
      creation = parameters;
      viewChannel = '$viewType/${arguments['id']}';
      final channel = MethodChannel('$viewType/${arguments['id']}');
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'state') {
          return {
            'title': 'Chapter 1',
            'url': landedPage,
            'canGoBack': true,
            'canGoForward': false,
          };
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
      messenger.setMockMethodCallHandler(launcher, null);
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          packageInfoProvider.overrideWithValue(
            PackageInfo(
              appName: 'Kuchie',
              packageName: 'app.kuchie',
              version: '2.5.0',
              buildNumber: '1',
            ),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => openInAppWebView(context, initialPage),
                child: const Text('Preview'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();
    expect(nativeUrls, [initialPage]);
    expect(launches, isEmpty);
    // The bars are native: Flutter hands them their words and the screen edges.
    final labels = creation!['labels'] as Map;
    expect(labels['close'], 'Close');
    expect(labels['openInBrowser'], 'Open in browser');
    expect(creation!['serverWebView'], false);
    expect(creation!.containsKey('topPadding'), isTrue);

    Future<void> nativeAction(String action) async {
      await messenger.handlePlatformMessage(
        viewChannel!,
        const StandardMethodCodec().encodeMethodCall(
          MethodCall('action', action),
        ),
        (_) {},
      );
      await tester.pumpAndSettle();
    }

    // A page that fails says why; a page shown again takes the message away.
    Future<void> nativeState(Map<String, Object?> state) async {
      await messenger.handlePlatformMessage(
        viewChannel!,
        const StandardMethodCodec().encodeMethodCall(
          MethodCall('stateChanged', state),
        ),
        (_) {},
      );
      await tester.pump(const Duration(seconds: 1));
    }

    await nativeState({
      'url': 'https://gone.example/',
      'failed': true,
      'failure': 'notFound',
    });
    expect(find.text("Couldn't load this page"), findsOneWidget);
    expect(find.textContaining("gone.example wasn't found"), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    await nativeState({'url': landedPage, 'failed': false, 'failure': ''});
    expect(find.text("Couldn't load this page"), findsNothing);

    await nativeAction('openInBrowser');
    expect(launches, [landedPage]);

    await nativeAction('reportIssue');
    final issue = Uri.parse(launches.last);
    expect(issue.path, endsWith('/issues/new'));
    expect(issue.queryParameters['body'], contains('Page: $landedPage\n'));

    await nativeAction('close');
    expect(find.text('Preview'), findsOneWidget);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets(
    'web links open in the Safari view, even from a dialog that closes',
    (tester) async {
      const page = 'https://kuchie.example/changelog';
      final messenger = tester.binding.defaultBinaryMessenger;
      final created = <String>[];
      final opened = <Object?>[];
      var canOpen = true;
      const safari = MethodChannel('kuchie/safari_page');
      messenger.setMockMethodCallHandler(safari, (call) async {
        opened.add(call.arguments);
        return canOpen;
      });
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
        call,
      ) async {
        if (call.method != 'create') return null;
        final arguments = call.arguments as Map;
        final parameters =
            const StandardMessageCodec().decodeMessage(
                  ByteData.sublistView(arguments['params'] as Uint8List),
                )
                as Map;
        created.add(parameters['url'] as String);
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
        messenger.setMockMethodCallHandler(safari, null);
      });

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (dialog) => TextButton(
                      onPressed: () {
                        launchUrlInWeb(dialog, page);
                        Navigator.pop(dialog);
                      },
                      child: const Text('Changelog'),
                    ),
                  ),
                  child: const Text('Update'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Update'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Changelog'));
      await tester.pumpAndSettle();
      expect(find.text('Changelog'), findsNothing);
      expect(opened, [
        {'url': page, 'dark': false},
      ]);
      expect(created, isEmpty);

      // Without one, the WebView opens it.
      canOpen = false;
      await tester.tap(find.text('Update'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Changelog'));
      await tester.pumpAndSettle();
      expect(created, [page]);
    },
    variant: const TargetPlatformVariant({TargetPlatform.iOS}),
  );
}
