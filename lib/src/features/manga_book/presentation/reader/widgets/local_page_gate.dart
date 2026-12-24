import 'dart:io';

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../widgets/server_image.dart';
import '../../../../local_collection/data/local_library_bridge.dart';

/// Shows [child] once the page at [url] is on this iPhone. Local mode reads
/// online chapters into files on demand; every other page passes straight
/// through.
class LocalPageGate extends HookConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
    final prepare = localPagePreparers[url];
    final attempt = useState(0);
    final future = useMemoized<Future<File>?>(
      // One already here shows at once, without a loading sign in between.
      () => prepare == null || File(Uri.parse(url).toFilePath()).existsSync()
          ? null
          : _prepare(prepare),
      [url, prepare, attempt.value],
    );
    final snapshot = useFuture(future);
    // A failed page joins the reader's Retry and the retry when back online.
    final reloads = ref.watch(failedReaderPageReloadsProvider);
    final failedNow = future != null && snapshot.hasError;
    useEffect(() {
      if (!failedNow) return null;
      Future<void> reload() async {
        if (context.mounted) attempt.value++;
      }

      reloads.add(reload);
      return () => reloads.remove(reload);
    }, [failedNow, reloads]);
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
