// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../../graphql/__generated__/schema.graphql.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../auth/data/auth_credentials_store.dart';
import '../../../data/extension_repository/extension_repository.dart';
import '../../source/controller/source_controller.dart';
import 'extension_controller.dart';
import 'extension_update_badge.dart';

part 'extension_actions.g.dart';

/// Refreshes sources after extension mutations, which register sources in the same transaction.
class ExtensionActions {
  ExtensionActions(this._ref);

  final Ref _ref;

  ExtensionRepository get _repository => _ref.read(extensionRepositoryProvider);

  Future<void> install(String pkgName, {String? languageCode}) =>
      _refreshAfter((current) => _install(pkgName, languageCode, current));

  Future<void> reinstall(String pkgName, {String? languageCode}) =>
      _refreshAfter((current) async {
        final repository = _repository;
        repository.permissions.require(Enum$UserPermission.INSTALL_EXTENSIONS);
        repository.permissions.require(
          Enum$UserPermission.UNINSTALL_EXTENSIONS,
        );
        await repository.checkReinstall(pkgName);
        if (!current()) return;
        await repository.uninstallExtension(pkgName);
        if (!current()) return;
        await _install(pkgName, languageCode, current);
      });

  Future<void> installFile(BuildContext context, {PlatformFile? file}) =>
      _refreshAfter(
        (_) => _repository.installExtensionFile(context, file: file),
      );

  Future<void> update(String pkgName) =>
      _refreshAfter((_) => _repository.updateExtension(pkgName));

  /// Updates [pkgNames] one by one. [extensionBulkUpdateProgressProvider] says
  /// which is updating and which wait, so every row shows its progress until
  /// the end, also after leaving the tab and coming back.
  Future<void> updateAll(List<String> pkgNames) async {
    final progress = _ref.read(extensionBulkUpdateProgressProvider.notifier);
    if (pkgNames.isEmpty ||
        _ref.read(extensionBulkUpdateProgressProvider).running) {
      return;
    }
    progress.begin(pkgNames);
    Object? failure;
    StackTrace? failureTrace;
    try {
      await _refreshAfter((current) async {
        try {
          await _repository.updateAllExtensions(
            pkgNames,
            onStart: (id) {
              if (current()) progress.start(id);
            },
            onDone: (id) {
              if (current()) progress.finish(id);
            },
          );
        } catch (error, trace) {
          // The ones that did update still leave the Update group.
          failure = error;
          failureTrace = trace;
        }
      });
    } finally {
      if (_ref.mounted) progress.clear();
    }
    if (failure != null) Error.throwWithStackTrace(failure!, failureTrace!);
  }

  Future<void> uninstall(String pkgName) =>
      _refreshAfter((_) => _repository.uninstallExtension(pkgName));

  Future<void> _install(
    String pkgName,
    String? languageCode,
    bool Function() current,
  ) async {
    await _repository.installExtension(pkgName);
    if (!current()) return;
    if (languageCode.isNotBlank) _enableSourceLanguage(languageCode!);
  }

  // An empty saved filter means all languages were deliberately disabled.
  void _enableSourceLanguage(String code) {
    final enabled = _ref.read(sourceLanguageFilterProvider);
    if (enabled.isNotBlank && !enabled!.contains(code)) {
      _ref
          .read(sourceLanguageFilterProvider.notifier)
          .update({...enabled, code}.toList());
    }
  }

  /// Reloads the extension list. [force] is for a refresh the person asked
  /// for: Local mode then asks every store again instead of using the
  /// listings it fetched in the last 30 minutes.
  Future<void> refreshList({bool force = false}) async {
    final session = _ref
        .read(authCredentialsStoreProvider.notifier)
        .captureSession();
    if (!_ref.mounted || !session()) return;
    if (force) _repository.forgetStoreRefresh();
    _ref.invalidate(extensionProvider);
    await _ref.read(extensionProvider.future);
    if (!_ref.mounted || !session()) return;
    _ref.invalidate(extensionUpdateBadgeCountProvider);
  }

  Future<void> _refreshAfter(
    Future<void> Function(bool Function()) mutate,
  ) async {
    final session = _ref
        .read(authCredentialsStoreProvider.notifier)
        .captureSession();
    bool current() => _ref.mounted && session();
    if (!current()) return;
    await mutate(current);
    if (!current()) return;
    _ref.invalidate(sourceListProvider);
    return refreshList();
  }
}

/// Update all while it runs: the extensions waiting, the one updating now and
/// those done. It lives outside the screen so a tab switch keeps it.
@immutable
class ExtensionBulkUpdate {
  const ExtensionBulkUpdate({
    this.waiting = const [],
    this.current,
    this.done = const {},
  });

  final List<String> waiting;
  final String? current;
  final Set<String> done;

  bool get running => current != null || waiting.isNotEmpty;

  int get total => waiting.length + done.length + (current == null ? 0 : 1);

  /// 1-based number of the extension being updated now, for "2/5".
  int get position => done.length < total ? done.length + 1 : total;
}

@Riverpod(keepAlive: true)
class ExtensionBulkUpdateProgress extends _$ExtensionBulkUpdateProgress {
  @override
  ExtensionBulkUpdate build() => const ExtensionBulkUpdate();

  void begin(List<String> ids) =>
      state = ExtensionBulkUpdate(waiting: List.unmodifiable(ids));

  void start(String id) => state = ExtensionBulkUpdate(
    waiting: [
      for (final waiting in state.waiting)
        if (waiting != id) waiting,
    ],
    current: id,
    done: state.done,
  );

  void finish(String id) => state = ExtensionBulkUpdate(
    waiting: state.waiting,
    current: state.current == id ? null : state.current,
    done: {...state.done, id},
  );

  void clear() => state = const ExtensionBulkUpdate();
}

// Keep alive across awaited button actions so their refresh can still run.
@Riverpod(keepAlive: true)
ExtensionActions extensionActions(Ref ref) => ExtensionActions(ref);
