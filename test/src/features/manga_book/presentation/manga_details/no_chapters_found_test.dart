import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/local_collection/data/local_manga_book_repository.dart';
import 'package:kuchie/src/features/manga_book/data/manga_book/manga_book_repository.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/widgets/no_chapters_found.dart';
import 'package:kuchie/src/features/sync/controller/server_mode.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// Away from the server, a series only the server reads showed "Local source
/// isn't installed. Install it…", an extension no iPhone can have.
void main() {
  Future<ProviderContainer> pump(
    WidgetTester tester, {
    required bool away,
    required bool serverOnly,
    int kept = 0,
    void Function()? onRefresh,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          serverModeProvider.overrideWith(() => _Mode(away: away)),
          serverAwayWatcherProvider.overrideWith((ref) => _Watcher(ref)),
          mangaBookRepositoryProvider.overrideWith(
            (ref) => _Repository(ref, serverOnly: serverOnly),
          ),
          missingExtensionProvider.overrideWith(
            (ref, mangaId) async => 'Local source',
          ),
          keptReadsProvider.overrideWith((ref, mangaId) async => kept),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: NoChaptersFound(mangaId: 1, onRefresh: onRefresh ?? () {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(Scaffold)));
  }

  testWidgets('a server-only series away from the server asks for it', (
    tester,
  ) async {
    var refreshed = 0;
    final container = await pump(
      tester,
      away: true,
      serverOnly: true,
      onRefresh: () => refreshed++,
    );
    expect(find.text('Needs a connection to the server'), findsOneWidget);
    expect(find.textContaining("isn't installed"), findsNothing);
    expect(find.text('Extensions'), findsNothing);

    await tester.tap(find.text('Refresh'));
    expect(refreshed, 1);
    expect((container.read(serverAwayWatcherProvider) as _Watcher).checks, 1);
  });

  testWidgets('with the server at hand the missing extension is named', (
    tester,
  ) async {
    await pump(tester, away: false, serverOnly: true);
    expect(find.textContaining("Local source isn't installed"), findsOneWidget);
    expect(find.text('Extensions'), findsOneWidget);
  });

  testWidgets('a series an extension reads still asks for it when away', (
    tester,
  ) async {
    await pump(tester, away: true, serverOnly: false);
    expect(find.textContaining("Local source isn't installed"), findsOneWidget);
    expect(find.text('Needs a connection to the server'), findsNothing);
  });

  testWidgets('read marks kept for the missing extension are counted', (
    tester,
  ) async {
    await pump(tester, away: false, serverOnly: false, kept: 12);
    expect(
      find.text(
        "Local source isn't installed. Your 12 read chapters stay saved "
        'until you install it.',
      ),
      findsOneWidget,
    );
    expect(find.text('Extensions'), findsOneWidget);
  });
}

class _Mode extends ServerMode {
  _Mode({required bool away}) : _isAway = away;

  final bool _isAway;

  @override
  bool build() => false;

  @override
  bool get wanted => true;

  @override
  bool get away => _isAway;
}

class _Watcher extends ServerAwayWatcher {
  _Watcher(super.ref);

  int checks = 0;

  @override
  Future<bool> check() async {
    checks++;
    return false;
  }
}

class _Repository extends LocalMangaBookRepository {
  _Repository(Ref ref, {required this.serverOnly})
    : super(
        ref,
        GraphQLClient(
          link: HttpLink('http://127.0.0.1:1'),
          cache: GraphQLCache(),
        ),
      );

  final bool serverOnly;

  @override
  Future<bool> readByServerOnly(int mangaId) async => serverOnly;
}
