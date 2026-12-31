// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../routes/router_config.dart';
import '../../../utils/misc/toast/toast.dart';
import '../../library/presentation/library/controller/category_library_options.dart';
import '../data/files/import_support.dart';
import '../data/files/native_import_support.dart';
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
  }

  void _refresh() {
    if (!mounted) return;
    reloadImportedFiles(ref.invalidate);
    ref.invalidate(localHistoryIndexProvider);
  }

  Future<void> _pick() async {
    if (_importing) return;
    _importing = true;
    try {
      // iOS hands over copies, Android too unless a folder was picked; the
      // originals stay where they are.
      final paths = await FilePicker.pickFileAndDirectoryPaths();
      if (paths.isEmpty || !mounted) return;
      final result = await _import(paths);
      if (!mounted) return;
      _refresh();
      // A new tab would go unnoticed behind the open one.
      if (result.imported.isNotEmpty) {
        ref.read(libraryActiveCategoryProvider.notifier).update(filesTabId);
      }
      await showImportResult(context, result);
    } catch (error) {
      if (mounted) localFailure(context, error);
    } finally {
      _importing = false;
    }
  }

  Future<ImportResult> _import(List<String> paths) async {
    // Small files are done before anyone wonders.
    final waiting = Timer(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      showAppNotice(localText(context, 'Importing…', 'Mengimpor…'));
    });
    try {
      final services = await ref.read(localCollectionServicesProvider.future);
      return await services.catalog.importFiles(
        paths,
        ownsFiles: defaultTargetPlatform == TargetPlatform.iOS,
        support: const NativeImportSupport(),
        askPassword: (name, wrong) async {
          waiting.cancel();
          final shown = rootNavigatorKey.currentContext;
          return shown == null || !shown.mounted
              ? null
              : askPdfPassword(shown, name, wrong: wrong);
        },
      );
    } finally {
      waiting.cancel();
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
