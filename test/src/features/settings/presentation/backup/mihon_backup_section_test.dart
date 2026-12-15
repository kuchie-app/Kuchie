import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/settings/presentation/backup/widgets/mihon_backup/mihon_backup_section.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('a row shows its progress and ignores taps while busy', (
    tester,
  ) async {
    final finish = Completer<String?>();
    MihonBackupProgress? report;
    var runs = 0;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: MihonBackupSection(
              onCreate: (context, progress) {
                runs++;
                report = progress;
                return finish.future;
              },
              onImport: (context, progress) async => null,
            ),
          ),
        ),
      ),
    );

    expect(find.text('A .tachibk file Mihon can restore'), findsOneWidget);
    await tester.tap(find.text('Create Mihon backup'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Preparing…'), findsOneWidget);

    report!(3, 12);
    await tester.pump();
    expect(find.text('Checking chapters 3 of 12'), findsOneWidget);
    expect(
      tester
          .widget<CircularProgressIndicator>(
            find.byType(CircularProgressIndicator),
          )
          .value,
      0.25,
    );

    await tester.tap(find.text('Create Mihon backup'));
    await tester.tap(find.text('Import Mihon backup'));
    await tester.pump();
    expect(runs, 1);

    finish.complete(null);
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('A .tachibk file Mihon can restore'), findsOneWidget);
  });

  testWidgets('a long backup stops at once and ends unseen', (tester) async {
    final finish = Completer<String?>();
    MihonBackupProgress? report;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: MihonBackupSection(
              onCreate: (context, progress) {
                report = progress;
                return finish.future;
              },
              onImport: (context, progress) async => null,
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Create Mihon backup'));
    await tester.pump();
    // Nothing to stop while preparing.
    expect(find.text('Stop'), findsNothing);
    expect(report!(1, 40), isTrue);
    await tester.pump();
    await tester.tap(find.text('Stop'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('A .tachibk file Mihon can restore'), findsOneWidget);

    // The stopped run hears so, and its end changes nothing.
    expect(report!(2, 40), isFalse);
    await tester.pump();
    expect(find.text('Checking chapters 2 of 40'), findsNothing);
    finish.complete('42 series saved');
    await tester.pumpAndSettle();
    expect(find.text('42 series saved'), findsNothing);
  });

  testWidgets('the import row keeps work that goes on elsewhere', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: MihonBackupSection(
              onCreate: (context, progress) async => null,
              onImport: (context, progress) async => null,
              importTrailing: const Text('restoring'),
              server: true,
            ),
          ),
        ),
      ),
    );
    expect(find.text('restoring'), findsOneWidget);
    expect(find.text('Restore a .tachibk from Mihon'), findsOneWidget);
  });
}
