import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/confirm_bulk_download_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// It was English in every language.
void main() {
  Future<List<bool>> ask(
    WidgetTester tester, {
    required bool toDevice,
    String? note,
  }) async {
    final answers = <bool>[];
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('id'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => answers.add(
                await confirmBulkDownload(
                  context,
                  what: '2 seri',
                  toDevice: toDevice,
                  note: note,
                ),
              ),
              child: const Text('ask'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('ask'));
    await tester.pumpAndSettle();
    return answers;
  }

  testWidgets('asks in the language of the app', (tester) async {
    final answers = await ask(tester, toDevice: false, note: 'Semua bab');
    expect(find.text('Unduh ke server: 2 seri'), findsOneWidget);
    expect(find.text('Semua bab'), findsOneWidget);
    await tester.tap(find.text('Unduh'));
    await tester.pumpAndSettle();
    expect(answers, [true]);
  });

  testWidgets('for this device, with nothing more to say', (tester) async {
    final answers = await ask(tester, toDevice: true);
    expect(find.text('Unduh ke perangkat ini: 2 seri'), findsOneWidget);
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    expect(answers, [false]);
  });
}
