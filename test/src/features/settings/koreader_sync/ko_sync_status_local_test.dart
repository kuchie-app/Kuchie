import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/settings/presentation/koreader_sync/data/koreader_sync_repository.dart';
import 'package:kuchie/src/features/settings/presentation/koreader_sync/domain/koreader_sync_domain.dart';

/// Local mode on a fresh install asked the default server address for the
/// KOReader sync status on every chapter and was refused each time.
void main() {
  ProviderContainer container({
    required bool local,
    required void Function() asked,
  }) {
    final c = ProviderContainer(
      overrides: [
        localLibraryActiveProvider.overrideWithValue(local),
        koreaderSyncRepositoryProvider.overrideWithValue(
          _CountingRepository(asked),
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('Local mode without a server never asks for the status', () async {
    var asks = 0;
    final c = container(local: true, asked: () => asks++);
    final status = await c.read(koSyncStatusProvider.future);
    expect(status.isLoggedIn, isFalse);
    expect(asks, 0);
  });

  test('with a server the status still comes from it', () async {
    var asks = 0;
    final c = container(local: false, asked: () => asks++);
    final status = await c.read(koSyncStatusProvider.future);
    expect(status.isLoggedIn, isTrue);
    expect(asks, 1);
  });
}

class _CountingRepository implements KoreaderSyncRepository {
  _CountingRepository(this.asked);

  final void Function() asked;

  @override
  Future<KoSyncStatus> status() async {
    asked();
    return const KoSyncStatus(isLoggedIn: true);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
