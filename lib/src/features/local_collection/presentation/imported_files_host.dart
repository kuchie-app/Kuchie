// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../routes/router_config.dart';
import '../../../utils/extensions/custom_extensions.dart';
import '../../../utils/misc/toast/toast.dart';
import '../../../utils/picked_copies.dart';
import '../../../utils/platform/platform_runtime.dart';
import '../../library/presentation/library/controller/category_library_options.dart';
import '../data/files/import_support.dart';
import '../data/files/native_import_support.dart';
import '../data/files/opened_files.dart';
import '../data/local_collection_providers.dart';
import '../data/local_history_bridge.dart';
import '../data/local_library_bridge.dart';
import 'import_messages.dart';
import 'local_ui.dart';

/// Imports the reader's own files, in Local and Server mode alike. It wraps
/// the main shell, inside what each mode adds.
class ImportedFilesHost extends ConsumerStatefulWidget {
  const ImportedFilesHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<ImportedFilesHost> createState() => _ImportedFilesHostState();
}

class _ImportedFilesHostState extends ConsumerState<ImportedFilesHost> {
  bool _importing = false;

  @override
  void initState() {
    super.initState();
    final actions = ref.read(localLibraryActionsProvider);
    actions.importFiles = () => unawaited(_pick());
    // Local mode's home reloads its own screens (see LocalModeHost).
    if (!ref.read(localLibraryActiveProvider)) actions.changed = _refresh;
    // Kuchie may have been launched with a file.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(openedFilesProvider).isNotEmpty) {
        unawaited(_takeOpened());
      }
    });
  }

  void _refresh() {
    if (!mounted) return;
    reloadImportedFiles(ref.invalidate);
    ref.invalidate(localHistoryIndexProvider);
  }

  Future<void> _pick() => _run(() async {
    // Both systems hand over copies; the originals stay where they are. On
    // Android the picker takes files only, and the plugin's list of paths has
    // %20 for a space.
    final paths = isAndroidRuntime
        ? [for (final file in await FilePicker.pickFiles()) ?file.path]
        : await FilePicker.pickFileAndDirectoryPaths();
    if (paths.isEmpty || !mounted) return;
    final ImportResult result;
    try {
      result = await _import(
        paths,
        copies: isAndroidRuntime || defaultTargetPlatform == TargetPlatform.iOS,
      );
    } finally {
      unawaited(discardPickedCopies(paths));
    }
    await _finish(result);
  });

  /// Imports what another app opened in Kuchie; a single one opens at once.
  Future<void> _takeOpened() => _run(() async {
    // iOS brings several one by one.
    await Future<void>.delayed(const Duration(milliseconds: 150));
    if (!mounted) return;
    final paths = ref.read(openedFilesProvider.notifier).take();
    if (paths.isEmpty) return;
    final ImportResult result;
    try {
      result = await _import(paths, copies: true);
    } finally {
      unawaited(discardPickedCopies(paths));
    }
    if (!mounted) return;
    if (result.failed.isEmpty && result.imported.length == 1) {
      await _read(result.imported.single);
    } else {
      final shown = rootNavigatorKey.currentContext;
      if (shown != null && shown.mounted && result.imported.isNotEmpty) {
        const LibraryRoute(categoryId: filesTabId).go(shown);
      }
      await _finish(result);
    }
  });

  /// One import at a time; files that came meanwhile follow.
  Future<void> _run(Future<void> Function() work) async {
    if (_importing) return;
    _importing = true;
    try {
      await work();
    } catch (error) {
      if (mounted) localFailure(context, error);
    } finally {
      _importing = false;
    }
    if (mounted && ref.read(openedFilesProvider).isNotEmpty) {
      unawaited(_takeOpened());
    }
  }

  Future<void> _finish(ImportResult result) async {
    if (!mounted) return;
    _refresh();
    if (result.imported.isNotEmpty) unawaited(_showTab());
    final shown = rootNavigatorKey.currentContext;
    if (shown != null && shown.mounted) await showImportResult(shown, result);
  }

  /// A new tab would go unnoticed behind the open one.
  Future<void> _showTab() async {
    await ref.read(hasImportedFilesProvider.future);
    await ref.read(localLibraryIndexProvider.future);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    ref.read(libraryActiveCategoryProvider.notifier).update(filesTabId);
  }

  Future<void> _read(({String seriesId, String chapterId}) file) async {
    _refresh();
    // Its page and reader are found by the numbers the Library gives.
    await ref.read(localLibraryIndexProvider.future);
    final shown = rootNavigatorKey.currentContext;
    if (shown == null || !shown.mounted) return;
    final mangaId = localLibraryId(file.seriesId);
    // Back leads to its page, as from History.
    if (!shown.usesDesktopShell) {
      unawaited(MangaRoute(mangaId: mangaId).push<void>(shown));
    }
    unawaited(
      ReaderRoute(
        mangaId: mangaId,
        chapterId: localChapterNumber(file.seriesId, file.chapterId),
      ).push<void>(shown),
    );
  }

  Future<ImportResult> _import(
    List<String> paths, {
    required bool copies,
  }) async {
    final importing = localText(context, 'Importing…', 'Mengimpor…');
    final notice = ValueNotifier(importing);
    Timer? waiting;
    VoidCallback? close;
    // Small files are done before anyone wonders. A large one takes an old
    // phone a while, so the notice stays until it is in.
    void show() => waiting = Timer(const Duration(milliseconds: 600), () {
      if (mounted) close = showOngoingNotice(notice);
    });
    void hide() {
      waiting?.cancel();
      close?.call();
      close = null;
    }

    show();
    try {
      final services = await ref.read(localCollectionServicesProvider.future);
      return await services.catalog.importFiles(
        paths,
        ownsFiles: copies,
        support: const NativeImportSupport(),
        onProgress: (done, total) {
          if (total > 1 && done < total) {
            notice.value = '$importing ${done + 1}/$total';
          }
        },
        askPassword: (name, wrong) async {
          hide();
          final shown = rootNavigatorKey.currentContext;
          if (shown == null || !shown.mounted) return null;
          final password = await askPdfPassword(shown, name, wrong: wrong);
          show();
          return password;
        },
      );
    } finally {
      hide();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(openedFilesProvider, (_, paths) {
      if (paths.isNotEmpty) unawaited(_takeOpened());
    });
    return widget.child;
  }
}
