import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/browse_center/presentation/extension/controller/extension_update_badge.dart';
import 'package:kuchie/src/features/manga_book/data/updates/updates_repository.dart';
import 'package:kuchie/src/features/offline/data/offline_nav_status.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/routes/router_config.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The page went black as soon as the reader opened over it, and came back
/// only once the reader had gone.
void main() {
  const series = Color(0xFF00C000);
  const pages = Color(0xFF0000FF);
  const nextPages = Color(0xFFFF0000);
  final screen = GlobalKey();
  late GoRouter router;
  late int readersMade;

  GoRouter routerOf() {
    final quickSearch = $appRoutes.whereType<ShellRoute>().first;
    final details = quickSearch.routes.whereType<ShellRoute>().first;
    final manga = details.routes.whereType<GoRoute>().firstWhere(
      (route) => route.path == Routes.mangaRoute,
    );
    final reader = manga.routes.single as GoRoute;
    return GoRouter(
      initialLocation: const MangaRoute(mangaId: 1).location,
      routes: [
        ShellRoute(
          navigatorKey: quickSearch.navigatorKey,
          builder: (context, state, child) => child,
          routes: [
            ShellRoute(
              navigatorKey: details.navigatorKey,
              pageBuilder: details.pageBuilder,
              routes: [
                GoRoute(
                  path: manga.path,
                  builder: (_, _) =>
                      const ColoredBox(color: series, child: SizedBox.expand()),
                  routes: [
                    GoRoute(
                      path: reader.path,
                      parentNavigatorKey: reader.parentNavigatorKey,
                      pageBuilder: (context, state) {
                        final vertical =
                            state.uri.queryParameters['trans-vertical'];
                        return ReaderRoute(
                          mangaId: 1,
                          chapterId: 1,
                          transVertical: vertical == null
                              ? null
                              : vertical == 'true',
                          toPrev:
                              state.uri.queryParameters['to-prev'] == 'true',
                        ).pageWith(
                          context,
                          state.pageKey,
                          _Pages(
                            color: state.pathParameters['chapterId'] == '1'
                                ? pages
                                : nextPages,
                            made: () => readersMade++,
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  Future<void> pump(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(400, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    readersMade = 0;
    SharedPreferences.setMockInitialValues(const {});
    final prefs = await SharedPreferences.getInstance();
    router = routerOf();
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          downloadsPausedBadgeProvider.overrideWith((ref) => false),
          extensionUpdateBadgeCountProvider.overrideWith((ref) async => 0),
          failedUpdatesProvider.overrideWith((ref) async => []),
        ],
        child: RepaintBoundary(
          key: screen,
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The colours across the middle of the screen, from left to right, or from
  /// top to bottom.
  Future<List<Color>> across(
    WidgetTester tester, {
    bool vertical = false,
  }) async {
    final boundary =
        screen.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    return (await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      image.dispose();
      Color at(int pixel) => Color.fromARGB(
        255,
        bytes.getUint8(pixel * 4),
        bytes.getUint8(pixel * 4 + 1),
        bytes.getUint8(pixel * 4 + 2),
      );
      return [
        if (vertical)
          for (var y = 0; y < 800; y++) at(y * 400 + 200)
        else
          for (var x = 0; x < 400; x++) at(400 * 400 + x),
      ];
    }))!;
  }

  /// Nothing black but the reader's own edge, a pixel wide.
  void expectNoBlack(List<Color> row, {String? reason}) => expect(
    row.where((color) => color.r < .2 && color.g < .2 && color.b < .2).length,
    lessThan(2),
    reason: reason,
  );

  /// Where the reader's left edge is in each frame, until nothing moves.
  Future<List<int>> watch(WidgetTester tester) async {
    final edges = <int>[];
    for (var i = 0; i < 80 && tester.hasRunningAnimations; i++) {
      final row = await across(tester);
      expectNoBlack(row, reason: 'frame $i');
      final edge = row.indexWhere(
        (color) => color == pages || color == nextPages,
      );
      edges.add(edge < 0 ? 400 : edge);
      // The page under the reader, up to its edge.
      if (edges.last > 30) expect(row.first, series, reason: 'frame $i');
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(edges.length, greaterThan(10));
    return edges;
  }

  void push() => unawaited(
    router.push(const ReaderRoute(mangaId: 1, chapterId: 1).location),
  );

  testWidgets('opens and closes with the page in sight', (tester) async {
    await pump(tester);
    push();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    final opening = await watch(tester);
    expect(opening, [...opening]..sort((a, b) => b - a));
    expect(opening.where((edge) => edge > 20 && edge < 380), isNotEmpty);
    expect((await across(tester)).toSet(), {pages});

    router.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    final closing = await watch(tester);
    expect(closing, [...closing]..sort((a, b) => a - b));
    expect((await across(tester)).toSet(), {series});
    expect(readersMade, 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('closes the same way after a change of chapter', (tester) async {
    await pump(tester);
    push();
    await tester.pumpAndSettle();
    for (final vertical in [false, true]) {
      unawaited(
        router.pushReplacement(
          ReaderRoute(
            mangaId: 1,
            chapterId: 2,
            transVertical: vertical,
          ).location,
        ),
      );
      await tester.pumpAndSettle();
    }
    expect(readersMade, 3);
    router.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    final closing = await watch(tester);
    expect(closing, [...closing]..sort((a, b) => a - b));
    expect((await across(tester)).toSet(), {series});
    // Closing did not build the reader again.
    expect(readersMade, 3);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets(
    'a chapter slides over the one before it',
    (tester) async {
      await pump(tester);
      for (final vertical in [false, true]) {
        for (final toPrev in [false, true]) {
          push();
          await tester.pumpAndSettle();
          unawaited(
            router.pushReplacement(
              ReaderRoute(
                mangaId: 1,
                chapterId: 2,
                transVertical: vertical,
                toPrev: toPrev,
              ).location,
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 1));
          final covered = <int>[];
          for (var i = 0; i < 80 && tester.hasRunningAnimations; i++) {
            final line = await across(tester, vertical: vertical);
            expectNoBlack(line, reason: '$vertical $toPrev, frame $i');
            // Only the two chapters, not the page under them.
            expect(line, isNot(contains(series)));
            final next = line.where((color) => color == nextPages).length;
            if (next > 0 && next < line.length - 1) {
              expect(line.first, toPrev ? nextPages : pages);
              expect(line.last, toPrev ? pages : nextPages);
            }
            covered.add(next);
            await tester.pump(const Duration(milliseconds: 16));
          }
          expect(covered.length, inInclusiveRange(10, 25));
          expect(covered, [...covered]..sort());
          expect((await across(tester)).toSet(), {nextPages});
          router.pop();
          await tester.pumpAndSettle();
          expect((await across(tester)).toSet(), {series});
        }
      }
      expect(readersMade, 8);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );

  testWidgets('a swipe from the edge still follows the finger', (tester) async {
    await pump(tester);
    push();
    await tester.pumpAndSettle();
    final finger = await tester.startGesture(const Offset(5, 400));
    for (var i = 0; i < 25; i++) {
      await finger.moveBy(const Offset(10, 0));
      await tester.pump(const Duration(milliseconds: 16));
      final row = await across(tester);
      expectNoBlack(row);
      if (i > 3) expect(row.indexOf(pages), closeTo((i + 1) * 10, 20));
    }
    await finger.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 1));
    expect((await across(tester)).toSet(), {series});
    await tester.pumpAndSettle();
    expect(readersMade, 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('Android: no black either way', (tester) async {
    await pump(tester);
    for (final go in [push, () => router.pop()]) {
      go();
      await tester.pump();
      for (var i = 0; i < 80 && tester.hasRunningAnimations; i++) {
        expectNoBlack(await across(tester));
        await tester.pump(const Duration(milliseconds: 16));
      }
    }
    expect((await across(tester)).toSet(), {series});
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}

class _Pages extends StatefulWidget {
  const _Pages({required this.color, required this.made});

  final Color color;
  final VoidCallback made;

  @override
  State<_Pages> createState() => _PagesState();
}

class _PagesState extends State<_Pages> {
  @override
  void initState() {
    super.initState();
    widget.made();
  }

  @override
  Widget build(BuildContext context) =>
      ColoredBox(color: widget.color, child: const SizedBox.expand());
}
