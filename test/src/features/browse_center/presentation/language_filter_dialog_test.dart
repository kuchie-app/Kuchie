import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/browse_center/presentation/extension/controller/extension_controller.dart';
import 'package:kuchie/src/features/browse_center/presentation/extension/widgets/extension_language_filter_dialog.dart';
import 'package:kuchie/src/features/browse_center/presentation/source/controller/source_controller.dart'
    hide SourceLanguageFilter;
import 'package:kuchie/src/features/browse_center/presentation/source/widgets/source_language_filter.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/compact_switch.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Languages extends SourceFilterLangMap {
  _Languages(this.codes);

  final List<String> codes;

  @override
  Map<String, bool> build() => {for (final code in codes) code: true};
}

const _many = [
  'ar', 'bg', 'bn', 'ca', 'cs', 'da', 'de', 'el', 'en', 'es', //
  'fa', 'fi', 'fr', 'he', 'hi', 'hr', 'hu', 'id', 'it', 'ja',
];

/// The dialog is as tall as its languages, and scrolls at half the screen.
void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget dialog,
    List<String> codes,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          sourceFilterLangMapProvider.overrideWith(() => _Languages(codes)),
          extensionFilterLangListProvider.overrideWithValue(codes),
        ],
        child: MaterialApp(
          theme: ThemeData(platform: debugDefaultTargetPlatformOverride),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: Center(child: dialog)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  for (final (name, dialog) in const [
    ('sources', SourceLanguageFilter()),
    ('extensions', ExtensionLanguageFilterDialog()),
  ]) {
    testWidgets(
      '$name: as tall as its languages',
      (tester) async {
        double list() => tester.getSize(find.byType(ListView)).height;

        await pump(tester, dialog, ['en', 'id']);
        final rows = tester
            .widgetList(find.byType(CompactSwitchListTile))
            .length;
        expect(rows, 2);
        expect(list(), lessThan(200));

        await pump(tester, dialog, _many);
        expect(list(), 400);
        await tester.scrollUntilVisible(
          find.text('日本語'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        expect(find.text('日本語').hitTestable(), findsOneWidget);

        await pump(tester, dialog, []);
        expect(find.text('No languages yet'), findsOneWidget);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.iOS,
        TargetPlatform.android,
      }),
    );
  }
}
