import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/local_collection/data/files/file_kind.dart';
import 'package:kuchie/src/features/local_collection/data/files/opened_files.dart';
import 'package:kuchie/src/features/local_collection/data/local_collection_services.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/local_collection/presentation/import_messages.dart';
import 'package:kuchie/src/features/local_collection/presentation/imported_files_host.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/routes/router_config.dart';
import 'package:kuchie/src/utils/picked_copies.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/local_collection_fakes.dart';

void main() {
  late Directory root;
  late LocalCollectionServices services;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    root = await Directory.systemTemp.createTemp('kuchie-opened-test');
    services = fakeLocalCollectionServices(root);
  });

  tearDown(() async {
    await services.catalog.close();
    await root.delete(recursive: true);
  });

  Future<ProviderContainer> show(WidgetTester tester, Widget child) async {
    final container = ProviderContainer(
      overrides: [
        localLibraryActiveProvider.overrideWithValue(false),
        ...localCollectionOverrides(services),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          navigatorKey: rootNavigatorKey,
          locale: const Locale('id'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: child,
        ),
      ),
    );
    return container;
  }

  testWidgets('a file that fails is named with its reason, the copy goes', (
    tester,
  ) async {
    final container = await show(
      tester,
      const ImportedFilesHost(child: SizedBox()),
    );
    final copies = [
      for (final name in ['Komik-03.cbr', 'Kosong.pdf'])
        File(p.join(root.path, 'opened', name)),
    ];
    await tester.runAsync(() async {
      for (final copy in copies) {
        await copy.create(recursive: true);
      }
      await copies.first.writeAsString('Rar!');
      // One by one, as iOS brings them.
      for (final copy in copies) {
        container.read(openedFilesProvider.notifier).add([copy.path]);
      }
      for (var i = 0; i < 100 && copies.any((c) => c.existsSync()); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pumpAndSettle();
    expect(find.text('Impor gagal'), findsOneWidget);
    expect(find.textContaining('Komik-03.cbr'), findsOneWidget);
    expect(find.textContaining('Kosong.pdf'), findsOneWidget);
    expect(container.read(openedFilesProvider), isEmpty);
    expect(copies.any((copy) => copy.existsSync()), isFalse);
    await tester.tap(find.text('OKE'));
    await tester.pumpAndSettle();
    expect(find.text('Impor gagal'), findsNothing);
  });

  testWidgets('every reason has a sentence of its own', (tester) async {
    late BuildContext context;
    await show(
      tester,
      Builder(
        builder: (built) {
          context = built;
          return const SizedBox();
        },
      ),
    );
    final sentences = {
      for (final problem in ImportProblem.values)
        importProblemText(context, problem),
    };
    expect(sentences, hasLength(ImportProblem.values.length));
  });

  testWidgets('a PDF asks for its password; Open sends it', (tester) async {
    late BuildContext context;
    await show(
      tester,
      Builder(
        builder: (built) {
          context = built;
          return const SizedBox();
        },
      ),
    );
    final answer = askPdfPassword(context, 'Rahasia.pdf', wrong: false);
    await tester.pumpAndSettle();
    expect(find.text('Rahasia.pdf'), findsOneWidget);
    expect(find.textContaining('berkata sandi'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'open');
    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();
    expect(await answer, 'open');
  });

  test('copies made elsewhere are never deleted', () async {
    final own = File(p.join(root.path, 'Mine.cbz'))..writeAsStringSync('x');
    await discardPickedCopies([own.path]);
    expect(own.existsSync(), isTrue);
  });
}
