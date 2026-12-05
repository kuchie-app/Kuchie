import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/routes/router_config.dart';

void main() {
  test('Downloads opened from More is a page under More, not the tab', () {
    expect(const MoreDownloadsRoute().location, '/more/downloads');
    expect(const DownloadsRoute().location, '/downloads');
    // Not a sync server tool: Local mode opens it too.
    expect(isSyncServerToolLocation('/more/downloads'), isFalse);
  });
}
