import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/sync/controller/sync_library_sizes.dart';
import 'package:kuchie/src/features/sync/domain/sync_status.dart';

void main() {
  test('the counts follow a running sync, and rest otherwise', () {
    // The first sync links series step by step under one unchanged status.
    expect(recountAfter(const SyncInProgress()), const Duration(seconds: 5));
    expect(recountAfter(const SyncOff()), isNull);
    expect(recountAfter(SyncIdle(lastSuccessAt: DateTime(2026))), isNull);
  });
}
