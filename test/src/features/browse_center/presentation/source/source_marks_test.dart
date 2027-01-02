import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/browse_center/data/source_repository/source_repository.dart';
import 'package:kuchie/src/features/browse_center/domain/source/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/browse_center/domain/source/source_model.dart';
import 'package:kuchie/src/features/browse_center/presentation/source/controller/source_controller.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/graphql/__generated__/schema.graphql.dart';
import 'package:shared_preferences/shared_preferences.dart';

SourceDto _source(int id) => SourceDto(
  $extension: Fragment$SourceDto$extension(
    pkgName: 'package.$id',
    isObsolete: false,
  ),
  displayName: 'Source $id',
  iconUrl: '',
  id: '$id',
  isConfigurable: false,
  contentWarning: Enum$ContentWarning.SAFE,
  lang: 'en',
  name: 'Source $id',
  supportsLatest: true,
  meta: const [],
);

/// A server that answers when told to.
class _SlowServer implements SourceRepository {
  List<SourceDto> sources = [for (var id = 0; id < 1000; id++) _source(id)];
  final asked = <String>[];
  final answers = Completer<void>();
  var refuses = false;

  Future<void> _take(String what, String id, String key, bool on) async {
    asked.add('$what $id $on');
    await answers.future;
    if (refuses) throw StateError('refused');
    sources = [
      for (final row in sources) row.id == id ? row.withMark(key, on) : row,
    ];
  }

  @override
  Future<List<SourceDto>?> getSourceList() async => sources;

  @override
  Future<void> setSourcePinned(String sourceId, bool pinned) =>
      _take('pin', sourceId, kSourcePinnedMetaKey, pinned);

  @override
  Future<void> setSourceHidden(String sourceId, bool hidden) =>
      _take('hide', sourceId, kSourceHiddenMetaKey, hidden);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _SlowServer server;
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    server = _SlowServer();
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(
          await SharedPreferences.getInstance(),
        ),
        localLibraryActiveProvider.overrideWithValue(false),
        sourceRepositoryProvider.overrideWithValue(server),
      ],
    );
    addTearDown(container.dispose);
    container.listen(visibleSourceListProvider, (_, _) {});
    await container.read(sourceListProvider.future);
  });

  SourceDto row(int id) => container
      .read(visibleSourceListProvider)
      .value!
      .singleWhere((source) => source.id == '$id');

  test('a pin and a hidden language show before the server answers', () async {
    final marks = container.read(sourceMarksProvider.notifier);
    final done = [
      marks.pin(row(3), true),
      marks.hide([for (var id = 100; id < 400; id++) '$id'], true),
    ];
    expect(row(3).isPinned, isTrue);
    expect(row(399).isHidden, isTrue);
    server.answers.complete();
    await Future.wait(done);
    await pumpEventQueue();
    expect(server.asked, hasLength(301));
    expect(container.read(sourceMarksProvider), isEmpty);
    expect(row(3).isPinned, isTrue);
    expect(row(399).isHidden, isTrue);
  });

  test('two quick taps end where the second one left it', () async {
    final marks = container.read(sourceMarksProvider.notifier);
    final done = [marks.pin(row(3), true), marks.pin(row(3), false)];
    expect(row(3).isPinned, isFalse);
    server.answers.complete();
    await Future.wait(done);
    await pumpEventQueue();
    expect(server.asked, ['pin 3 true', 'pin 3 false']);
    expect(row(3).isPinned, isFalse);
  });

  test('a refused pin goes back', () async {
    server.refuses = true;
    final done = container.read(sourceMarksProvider.notifier).pin(row(3), true);
    expect(row(3).isPinned, isTrue);
    server.answers.complete();
    await expectLater(done, throwsStateError);
    await pumpEventQueue();
    expect(row(3).isPinned, isFalse);
  });
}
