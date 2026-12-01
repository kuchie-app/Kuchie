import 'dart:io';

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../local_collection/data/local_library_bridge.dart';

/// Shows [child] once the page at [url] is on this iPhone. Local mode reads
/// online chapters into files on demand; every other page passes straight
/// through.
class LocalPageGate extends HookWidget {
  const LocalPageGate({
    super.key,
    required this.url,
    required this.loading,
    required this.failed,
    required this.child,
  });

  final String url;
  final Widget loading;
  final Widget Function(VoidCallback retry) failed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final prepare = localPagePreparers[url];
    final attempt = useState(0);
    final future = useMemoized<Future<File>?>(
      () => prepare == null ? null : _prepare(prepare),
      [url, prepare, attempt.value],
    );
    final snapshot = useFuture(future);
    if (future == null) return child;
    if (snapshot.hasError) return failed(() => attempt.value++);
    if (snapshot.connectionState != ConnectionState.done) return loading;
    return child;
  }

  /// A page can fail once (a busy source, a dropped connection) and fetch
  /// fine the next time, so try a few times before asking for a retry.
  Future<File> _prepare(Future<File> Function(String uri) prepare) async {
    for (var tries = 1; ; tries++) {
      try {
        return await prepare(url);
      } catch (_) {
        // Another reader of the page may have fetched it meanwhile.
        final file = File(Uri.parse(url).toFilePath());
        if (file.existsSync()) return file;
        if (tries == 3) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 600 * tries));
      }
    }
  }
}
