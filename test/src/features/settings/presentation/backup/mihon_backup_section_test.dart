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

    await tester.tap(find.text('Create Mihon-compatible backup'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    report!(3, 12);
    await tester.pump();
    expect(
      tester
          .widget<CircularProgressIndicator>(
            find.byType(CircularProgressIndicator),
          )
          .value,
      0.25,
    );

    await tester.tap(find.text('Create Mihon-compatible backup'));
    await tester.tap(find.text('Import Mihon backup'));
    await tester.pump();
    expect(runs, 1);

    finish.complete(null);
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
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
            ),
          ),
        ),
      ),
    );
    expect(find.text('restoring'), findsOneWidget);
  });
}
