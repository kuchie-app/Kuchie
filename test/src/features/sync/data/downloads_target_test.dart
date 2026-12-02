import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/sync/data/sync_state_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<SyncStateStore> store([Map<String, Object> values = const {}]) async {
    SharedPreferences.setMockInitialValues(values);
    return SyncStateStore(await SharedPreferences.getInstance());
  }

  test('downloads stay on the server by default', () async {
    expect((await store()).downloadsTarget, DownloadsTarget.server);
  });

  test('the 2.1 downloads checkbox reads as both', () async {
    final s = await store({'sync.keep.downloads': true});
    expect(s.downloadsTarget, DownloadsTarget.both);
  });

  test('a choice is kept and replaces the old checkbox', () async {
    final s = await store({'sync.keep.downloads': true});
    await s.setDownloadsTarget(DownloadsTarget.iphone);
    expect(s.downloadsTarget, DownloadsTarget.iphone);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('sync.keep.downloads'), isFalse);
  });

  test('where each choice keeps downloads', () {
    expect(DownloadsTarget.server.onServer, isTrue);
    expect(DownloadsTarget.server.onIphone, isFalse);
    expect(DownloadsTarget.iphone.onServer, isFalse);
    expect(DownloadsTarget.iphone.onIphone, isTrue);
    expect(DownloadsTarget.both.onServer, isTrue);
    expect(DownloadsTarget.both.onIphone, isTrue);
  });
}
