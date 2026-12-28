import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/manga_book/data/manga_book/manga_book_repository.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/manga_notes_screen.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/widgets/manga_notes_save.dart';
import 'package:kuchie/src/features/sync/controller/series_sides.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/webui_meta/webui_meta_codec.dart';
import 'package:material_ui/material_ui.dart';

/// Series 7 of the server is 70 on the side shown now.
class _Sides extends Fake implements SeriesSides {
  @override
  Future<int> current(int mangaId) async => mangaId * 10;
}

/// The page fills a phone's screen; on an iPad its bar is the shell's.
void _onPhone(WidgetTester tester) {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('failed notes save retains the draft and can be retried', (
    tester,
  ) async {
    _onPhone(tester);
    var attempts = 0;
    final server = <String, String>{};
    final working = _fakeMetaClient(server);
    final client = GraphQLClient(
      link: Link.function((request, [forward]) {
        if (++attempts == 1) throw Exception('down');
        return working.link.request(request);
      }),
      cache: GraphQLCache(),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          graphQlClientProvider.overrideWithValue(client),
          mangaBookRepositoryProvider.overrideWithValue(
            MangaBookRepository(client),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const MangaNotesScreen(
                    mangaId: 7,
                    seriesTitle: 'Series',
                    initialNotes: '',
                    existingMetas: {},
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'draft');
    await tester.tap(find.byIcon(FluentIcons.arrow_left_24_regular));
    await tester.pumpAndSettle();
    expect(find.byType(MangaNotesScreen), findsOneWidget);
    expect(find.text('draft'), findsOneWidget);
    await tester.tap(find.byIcon(FluentIcons.arrow_left_24_regular));
    await tester.pumpAndSettle();
    expect(find.byType(MangaNotesScreen), findsNothing);
    expect(server['webUI_notes'], 'draft');
  });

  testWidgets('what was typed before a switch goes to the side shown now', (
    tester,
  ) async {
    _onPhone(tester);
    final saved = <Object?>[];
    final client = _fakeMetaClient({}, onSave: saved.add);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          graphQlClientProvider.overrideWithValue(client),
          mangaBookRepositoryProvider.overrideWithValue(
            MangaBookRepository(client),
          ),
          seriesSidesProvider.overrideWithValue(_Sides()),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MangaNotesScreen(
            mangaId: 7,
            seriesTitle: 'Series',
            initialNotes: '',
            existingMetas: {},
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'draft');
    await tester.tap(find.byIcon(FluentIcons.arrow_left_24_regular));
    await tester.pumpAndSettle();
    expect(saved, [
      [70],
    ]);
  });

  for (final (initial, typing) in [('', true), ('Saved note', false)]) {
    testWidgets('notes "$initial" open with the keyboard: $typing', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: MangaNotesScreen(
              mangaId: 7,
              seriesTitle: 'Series',
              initialNotes: initial,
              existingMetas: const {},
            ),
          ),
        ),
      );
      await tester.pump();
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.autofocus, typing);
    });
  }

  test(
    'long notes save as chunks through a fake client and read back intact',
    () async {
      final server = <String, String>{
        'webUI_notes': 'another client wrote this',
      };
      final client = _fakeMetaClient(server);

      var saved = false;
      final note = "${'ab' * 2050}   \n  ";
      final repository = MangaBookRepository(client);
      final ok = await persistMangaNotes(
        repository: repository,
        mangaId: 7,
        rawText: note,
        onSaved: () => saved = true,
      );

      expect(ok, isTrue);
      expect(saved, isTrue);
      expect(server.containsKey('webUI_notes'), isFalse);
      expect(server['webUI_notes_length'], '2');
      expect(readWebUiValue(server, 'notes'), 'ab' * 2050);

      saved = false;
      final cleared = await persistMangaNotes(
        repository: repository,
        mangaId: 7,
        rawText: '   \n ',
        onSaved: () => saved = true,
      );
      expect(cleared, isTrue);
      expect(saved, isTrue);
      expect(readWebUiValue(server, 'notes'), isNull);
    },
  );
}

GraphQLClient _fakeMetaClient(
  Map<String, String> server, {
  void Function(Object? mangaIds)? onSave,
}) => GraphQLClient(
  link: Link.function((request, [forward]) {
    if (request.variables.containsKey('id')) {
      return Stream.value(
        Response(
          data: {
            '__typename': 'Query',
            'manga': {
              '__typename': 'MangaType',
              'meta': [
                for (final entry in server.entries)
                  {
                    '__typename': 'MangaMetaType',
                    'key': entry.key,
                    'value': entry.value,
                  },
              ],
            },
          },
          response: const {},
        ),
      );
    }
    final input =
        (request.variables['input'] as Map<String, dynamic>)['items'] as List;
    final item = (input.first as Map<String, dynamic>);
    if (item.containsKey('metas')) {
      onSave?.call(item['mangaIds']);
      for (final meta in (item['metas'] as List).cast<Map<String, dynamic>>()) {
        server[meta['key'] as String] = meta['value'] as String;
      }
      return Stream.value(
        Response(
          data: const {
            'setMangaMetas': {'__typename': 'SetMangaMetasPayload'},
            '__typename': 'Mutation',
          },
          response: const {},
        ),
      );
    }
    for (final key in (item['keys'] as List).cast<String>()) {
      server.remove(key);
    }
    return Stream.value(
      Response(
        data: const {
          'deleteMangaMetas': {'__typename': 'DeleteMangaMetasPayload'},
          '__typename': 'Mutation',
        },
        response: const {},
      ),
    );
  }),
  cache: GraphQLCache(),
);
