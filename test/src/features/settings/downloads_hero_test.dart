import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/settings/presentation/downloads/widgets/downloads_overview.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(Widget child, {TargetPlatform platform = TargetPlatform.iOS}) =>
    MaterialApp(
      theme: ThemeData(platform: platform),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: child),
    );

void main() {
  testWidgets('iOS shows the queue as a hero with the same two buttons', (
    tester,
  ) async {
    var toggled = 0;
    var concurrency = 0;
    Widget actions({required bool running, int left = 4}) => _app(
      DownloadsQueueActions(
        running: running,
        onToggle: () => toggled++,
        concurrency: 2,
        onConcurrency: () => concurrency++,
        left: left,
        progress: .6,
        current: 'QA Night Ferry, Chapter 3',
      ),
    );

    await tester.pumpWidget(actions(running: true));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Downloading'), findsOneWidget);
    expect(
      find.text('4 chapters left · QA Night Ferry, Chapter 3'),
      findsOneWidget,
    );
    await tester.tap(find.text('Pause'));
    await tester.tap(find.text('Concurrent: 2'));
    expect((toggled, concurrency), (1, 1));

    await tester.pumpWidget(actions(running: false));
    expect(find.text('Paused'), findsOneWidget);
    await tester.tap(find.text('Resume'));
    expect(toggled, 2);

    // Nothing waiting: no Pause or Resume, concurrency still reachable.
    await tester.pumpWidget(actions(running: false, left: 0));
    expect(find.text('All done'), findsOneWidget);
    expect(find.text('Resume'), findsNothing);
    expect(find.text('Concurrent: 2'), findsOneWidget);
  });

  testWidgets('the queue keeps its room with the largest text or a keyboard', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final (size, scale) in const [
      (Size(375, 583), 1.0),
      (Size(375, 583), 3.2),
      (Size(667, 319), 1.0),
      (Size(667, 119), 1.0),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        _app(
          MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(scale),
            ),
            child: DownloadsPageBody(
              top: [
                DownloadsQueueActions(
                  running: false,
                  onToggle: null,
                  concurrency: 2,
                  onConcurrency: () {},
                ),
                RecentlyDownloadedRow(onTap: () {}),
              ],
              queue: const SizedBox.expand(key: ValueKey('queue')),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull, reason: '$size at $scale');
      expect(
        tester.getSize(find.byKey(const ValueKey('queue'))).height,
        greaterThanOrEqualTo(size.height * .25),
      );
      final scrolls = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .maxScrollExtent;
      // With the usual text and room, nothing above the queue moves.
      if (scale == 1 && size.height > 300) expect(scrolls, 0);
    }
  });

  testWidgets('other platforms keep the two filled buttons', (tester) async {
    await tester.pumpWidget(
      _app(
        DownloadsQueueActions(
          running: true,
          onToggle: () {},
          concurrency: 1,
          onConcurrency: () {},
          left: 3,
        ),
        platform: TargetPlatform.android,
      ),
    );
    expect(find.text('Downloading'), findsNothing);
    expect(find.text('Pause'), findsOneWidget);
    expect(find.text('Concurrent: 1'), findsOneWidget);
  });
}
