import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/sync/controller/connect_analysis.dart';
import 'package:kuchie/src/features/sync/controller/server_mirror.dart';
import 'package:kuchie/src/features/sync/controller/sync_library_sizes.dart';
import 'package:kuchie/src/features/sync/data/suwayomi/suwayomi_identity.dart';
import 'package:kuchie/src/features/sync/data/sync_state_store.dart';
import 'package:kuchie/src/features/sync/domain/diagram/sync_methods.dart';
import 'package:kuchie/src/features/sync/domain/diagram/sync_scene.dart';
import 'package:kuchie/src/features/sync/presentation/diagram/fitted_label.dart';
import 'package:kuchie/src/features/sync/presentation/diagram/sync_diagram.dart';
import 'package:kuchie/src/features/sync/presentation/suwayomi_connect_flow.dart';
import 'package:kuchie/src/features/sync/presentation/sync_hero_card.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/motion/motion_tier.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Far more series than anyone has: whatever fits this fits a real library.
const _most = 9999999;

class _Mirror extends Fake implements ServerMirror {
  @override
  final progress = ValueNotifier(
    const MirrorProgress(
      library: MirrorStep.done,
      librarySeries: _most,
      extensions: MirrorStep.running,
      extensionsDone: _most - 1,
      extensionsTotal: _most,
      extensionsInstalled: _most - 1,
    ),
  );
}

class _Analysis extends ConnectAnalysis {
  const _Analysis(this.branch)
    : super(
        serverAddress: 'http://192.168.0.10:4567',
        localCount: _most,
        remoteCount: _most,
        match: const SeriesMatch(links: {}, onlyLocal: [], onlyRemote: []),
      );

  @override
  final ConnectBranch branch;
  @override
  int get matched => _most;
  @override
  int get onlyLocal => _most - 1;
  @override
  int get onlyRemote => _most - 2;
  @override
  int get sendable => 1;
  @override
  int get replaceable => _most;
  @override
  int get readableHere => 1;
}

/// Numbers on screen that broke over two lines, were cut, or came out too
/// small to read.
List<String> _unreadable(WidgetTester tester) {
  final found = <String>[];
  void visit(RenderObject object) {
    if (object is RenderParagraph && object.hasSize) {
      final text = object.text.toPlainText();
      // An address may go on below.
      if (text.contains('://')) return;
      for (final number in RegExp(r'[\d/]*\d').allMatches(text)) {
        final boxes = object.getBoxesForSelection(
          TextSelection(baseOffset: number.start, extentOffset: number.end),
        );
        if (boxes.map((box) => box.top.round()).toSet().length > 1) {
          found.add('broken: $text');
        }
      }
      if (object.didExceedMaxLines && text.contains(RegExp(r'\d'))) {
        found.add('cut: $text');
      }
      final scale = object.getTransformTo(null).getMaxScaleOnAxis();
      final size = object.text.style?.fontSize ?? 14;
      if (text.contains(RegExp(r'\d')) && size * scale < 7) {
        found.add('small (${(size * scale).toStringAsFixed(1)}): $text');
      }
    }
    object.visitChildren(visit);
  }

  visit(tester.binding.rootElement!.renderObject!);
  return found;
}

void main() {
  setUpAll(() async {
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      final font = File('assets/fonts/inter/Inter-$weight.ttf');
      await (FontLoader(
        'Inter',
      )..addFont(font.readAsBytes().then(ByteData.sublistView))).load();
    }
  });

  final pages = <String, Widget Function()>{
    for (final branch in ConnectBranch.values)
      'report ${branch.name}': () => ConnectReport(
        analysis: _Analysis(branch),
        choice: ConnectChoice.merge,
        onChoice: (_) {},
        onSave: (_) {},
      ),
    'progress': () => ConnectProgress(
      analysis: const _Analysis(ConnectBranch.differs),
      onOpen: () {},
    ),
    for (final status in suwayomiMethod.statuses)
      'sync ${status.name}': () => SyncHeroCard(
        scene: sceneFor(
          suwayomiMethod,
          status,
          figures: const SyncFigures(
            librarySize: _most,
            serverSize: _most - 1,
            pending: _most,
            progress: SyncProgress(_most - 1, _most),
            transfer: SyncProgress(_most - 1, _most),
          ),
        ),
      ),
    for (final status in suwayomiMethod.statuses)
      'drawing ${status.name}': () => SyncDiagram(
        scene: sceneFor(
          suwayomiMethod,
          status,
          figures: const SyncFigures(
            librarySize: _most,
            serverSize: _most - 1,
            pending: _most,
            progress: SyncProgress(_most - 1, _most),
            transfer: SyncProgress(_most - 1, _most),
          ),
        ),
      ),
  };

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    for (final scale in [1.0, 1.35, 2.0]) {
      testWidgets('ten million series, ${platform.name}, text at $scale', (
        tester,
      ) async {
        // The narrowest iPhone that runs Kuchie.
        await tester.binding.setSurfaceSize(const Size(320, 4000));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        SharedPreferences.setMockInitialValues({
          SyncStateStore.explainerSeenKey: true,
        });
        final preferences = await SharedPreferences.getInstance();
        final problems = <String>[];
        for (final locale in const [Locale('en'), Locale('id')]) {
          for (final MapEntry(key: name, value: page) in pages.entries) {
            await tester.pumpWidget(
              ProviderScope(
                key: UniqueKey(),
                overrides: [
                  sharedPreferencesProvider.overrideWithValue(preferences),
                  syncLibrarySizesProvider.overrideWith(
                    (ref) async => (library: _most, server: _most),
                  ),
                  serverMirrorProvider.overrideWithValue(_Mirror()),
                ],
                child: MaterialApp(
                  locale: locale,
                  localizationsDelegates:
                      AppLocalizations.localizationsDelegates,
                  supportedLocales: AppLocalizations.supportedLocales,
                  theme: ThemeData(platform: platform, fontFamily: 'Inter'),
                  builder: (context, child) =>
                      MediaQuery.withClampedTextScaling(
                        minScaleFactor: scale,
                        maxScaleFactor: scale,
                        child: MotionTierScope(
                          tier: MotionTier.off,
                          child: child!,
                        ),
                      ),
                  home: Scaffold(
                    body: name.startsWith('sync')
                        ? SingleChildScrollView(child: page())
                        : page(),
                  ),
                ),
              ),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 100));
            for (final problem in {
              ..._unreadable(tester),
              if (tester.takeException() case final error?)
                '$error'.split('\n').first,
            }) {
              problems.add('${locale.languageCode}, $name: $problem');
            }
          }
        }
        await tester.pumpWidget(const SizedBox());
        expect(problems, isEmpty, reason: problems.join('\n'));
      });
    }
  }

  test('the devices in the drawings keep any count readable', () {
    final sizes = <String>[];
    for (final (font, room) in [(10.0, 30.0), (11.0, 38.0), (9.5, 38.0)]) {
      for (var digits = 1; digits <= 12; digits++) {
        final n = math.pow(10, digits).toInt() - 1;
        for (final text in ['$n', '$n/$n', '+$n']) {
          for (final scale in [1.0, 1.2]) {
            final painter = fittedLabel(
              text,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: font,
                fontWeight: FontWeight.w700,
              ),
              width: room,
              textScaler: TextScaler.linear(scale),
            );
            final size = painter.text!.style!.fontSize! * scale;
            if (painter.width > room + .5 || size < 6.5) {
              sizes.add(
                '$text in $room: "${painter.text!.toPlainText()}" '
                'at ${size.toStringAsFixed(1)}, ${painter.width} wide',
              );
            }
            painter.dispose();
          }
        }
      }
    }
    expect(sizes, isEmpty, reason: sizes.join('\n'));
  });
}
