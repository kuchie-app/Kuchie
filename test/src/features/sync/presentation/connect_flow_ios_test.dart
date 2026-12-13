import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/sync/controller/connect_analysis.dart';
import 'package:kuchie/src/features/sync/controller/server_mirror.dart';
import 'package:kuchie/src/features/sync/controller/sync_library_sizes.dart';
import 'package:kuchie/src/features/sync/data/suwayomi/suwayomi_identity.dart';
import 'package:kuchie/src/features/sync/data/suwayomi/suwayomi_library_reader.dart';
import 'package:kuchie/src/features/sync/data/sync_state_store.dart';
import 'package:kuchie/src/features/sync/presentation/connect_ios_parts.dart';
import 'package:kuchie/src/features/sync/presentation/connect_stage.dart';
import 'package:kuchie/src/features/sync/presentation/suwayomi_connect_flow.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/motion/motion_tier.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeMirror extends Fake implements ServerMirror {
  _FakeMirror(MirrorProgress value) : progress = ValueNotifier(value);

  @override
  final ValueNotifier<MirrorProgress> progress;
}

LocalSeriesRef _local(String id) =>
    LocalSeriesRef(id: id, title: id, sourceId: 'p:1', locator: '/$id');

RemoteSeriesRef _remote(int id, String url) =>
    RemoteSeriesRef(id: id, title: url, sourceId: '1', url: '/$url');

final _differs = analyzeConnection(
  serverAddress: 'http://192.168.0.10:4567',
  local: [_local('a'), _local('b')],
  server: ServerLibrary(
    series: [_remote(1, 'a'), _remote(2, 'c')],
    packages: {'p'},
  ),
  localSourceIds: {'1'},
);

Future<void> _pump(
  WidgetTester tester,
  Widget body, {
  MirrorProgress mirror = const MirrorProgress(),
}) async {
  await tester.binding.setSurfaceSize(const Size(400, 2400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  SharedPreferences.setMockInitialValues({});
  final preferences = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        syncLibrarySizesProvider.overrideWith(
          (ref) async => (library: 2, server: 1),
        ),
        serverMirrorProvider.overrideWithValue(_FakeMirror(mirror)),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: MotionTierScope(
          tier: MotionTier.off,
          child: Scaffold(body: body),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('iOS report: bars, check rows and the button under them', (
    tester,
  ) async {
    var choice = ConnectChoice.merge;
    final saved = <ConnectChoice>[];
    await _pump(
      tester,
      StatefulBuilder(
        builder: (context, setState) => ConnectReport(
          analysis: _differs,
          choice: choice,
          onChoice: (value) => setState(() => choice = value),
          onSave: saved.add,
        ),
      ),
    );
    expect(find.byType(ConnectBars), findsOneWidget);
    expect(find.byType(RadioListTile<ConnectChoice>), findsNothing);
    expect(find.byType(ConnectPillButton), findsOneWidget);
    await tester.tap(find.text('Use the server library'));
    await tester.pump();
    expect(choice, ConnectChoice.useServer);
    // Removing a series still asks first.
    await tester.tap(find.text('Start sync'));
    await tester.pumpAndSettle();
    expect(
      find.text('Remove 1 series from the iPhone library?'),
      findsOneWidget,
    );
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(saved, [ConnectChoice.useServer]);
  });

  testWidgets('iOS copy: the steps as rows, done ones checked', (tester) async {
    await _pump(
      tester,
      ConnectProgress(analysis: _differs, onOpen: () {}),
      mirror: const MirrorProgress(
        library: MirrorStep.done,
        librarySeries: 3,
        extensions: MirrorStep.done,
      ),
    );
    await tester.pump();
    expect(find.text('All set'), findsOneWidget);
    expect(find.text('Server library ready'), findsOneWidget);
    expect(find.text('3 series on this iPhone'), findsOneWidget);
    expect(find.byType(ConnectStepMark), findsNWidgets(3));
    // Sync's page has the address; the design leaves it out here.
    expect(find.text('Connected'), findsNothing);
    expect(find.text('Open the server library'), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
