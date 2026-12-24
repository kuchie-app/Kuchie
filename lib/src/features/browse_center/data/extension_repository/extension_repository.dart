// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:graphql/client.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../global_providers/global_providers.dart';
import '../../../../graphql/__generated__/schema.graphql.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../account/data/account_permission.dart';
import '../../../local_collection/data/local_browse_repositories.dart';
import '../../../local_collection/data/local_library_bridge.dart';
import '../../domain/extension/extension_model.dart';
import 'graphql/__generated__/query.graphql.dart';
import 'graphql/__generated__/store_query.graphql.dart';
import 'store_extension_mapper.dart';

part 'extension_repository.g.dart';

class ExtensionRepository {
  final GraphQLClient client;

  ExtensionRepository(this.client, {required this.permissions});

  final AccountPermissionGuard permissions;

  Future<void> installExtensionFile(
    BuildContext context, {
    PlatformFile? file,
  }) async {
    permissions.require(Enum$UserPermission.INSTALL_EXTERNAL_EXTENSIONS);
    if ((file?.name).isBlank) {
      throw context.l10n.errorFilePick;
    }
    if (!(file!.name.endsWith('.apk'))) {
      throw context.l10n.errorFilePickUnknownExtension(".apk");
    }
    final upload = kIsWeb
        ? http.MultipartFile.fromBytes(
            'extensionFile',
            await file.readAsBytes(),
            filename: file.name,
          )
        : await http.MultipartFile.fromPath('extensionFile', file.path!);
    permissions.require(Enum$UserPermission.INSTALL_EXTERNAL_EXTENSIONS);
    await client
        .mutate$InstallExternalExtension(
          Options$Mutation$InstallExternalExtension(
            variables: Variables$Mutation$InstallExternalExtension(
              extensionFile: upload,
            ),
          ),
        )
        .getData((data) => null);
  }

  Future<void> installExtension(String pkgName) => permissions.run(
    Enum$UserPermission.INSTALL_EXTENSIONS,
    () => client
        .mutate$UpdateExtension(
          Options$Mutation$UpdateExtension(
            variables: Variables$Mutation$UpdateExtension(
              id: pkgName,
              install: true,
            ),
          ),
        )
        .getData((data) {}),
  );

  Future<void> uninstallExtension(String pkgName) => permissions.run(
    Enum$UserPermission.UNINSTALL_EXTENSIONS,
    () => client
        .mutate$UpdateExtension(
          Options$Mutation$UpdateExtension(
            variables: Variables$Mutation$UpdateExtension(
              id: pkgName,
              uninstall: true,
            ),
          ),
        )
        .getData((data) {}),
  );

  /// Removes [pkgName] and installs it again, unless [current] turns false in
  /// between. One that could not be installed again is refused before that.
  Future<void> reinstallExtension(
    String pkgName, {
    required bool Function() current,
  }) async {
    if (!current()) return;
    await uninstallExtension(pkgName);
    if (!current()) return;
    await installExtension(pkgName);
  }

  Future<void> updateExtension(String pkgName) => client
      .mutate$UpdateExtension(
        Options$Mutation$UpdateExtension(
          variables: Variables$Mutation$UpdateExtension(
            id: pkgName,
            update: true,
          ),
        ),
      )
      .getData((data) {});

  /// Updates [ids] one at a time, so the list can show which one is being
  /// updated and which are still waiting. One that fails does not stop the
  /// others; the first failure is thrown once all have run.
  Future<void> updateAllExtensions(
    List<String> ids, {
    void Function(String id)? onStart,
    void Function(String id)? onDone,
  }) async {
    Object? failure;
    StackTrace? failureTrace;
    for (final id in ids) {
      onStart?.call(id);
      try {
        await updateExtension(id);
      } catch (error, trace) {
        failure ??= error;
        failureTrace ??= trace;
      }
      onDone?.call(id);
    }
    if (failure != null) Error.throwWithStackTrace(failure, failureTrace!);
  }

  /// When each server (by its client) last asked its stores. A newer list
  /// than [_storesFresh] shows the server's saved one without asking again.
  static final _storesAskedAt = Expando<DateTime>();

  /// A refresh the person asked for, which waits for the stores.
  static final _storesForced = Expando<bool>();

  static final _storesAnswered = StreamController<void>.broadcast();

  static const _storesFresh = Duration(minutes: 30);

  /// Makes the next extension list ask every store again and wait for them,
  /// for a refresh the person asked for.
  void forgetStoreRefresh() {
    _storesAskedAt[client] = null;
    _storesForced[client] = true;
  }

  /// Queries the update count without triggering the server repository refresh mutation.
  Future<int> getExtensionUpdateCount() => client
      .query$ExtensionUpdateCount(
        Options$Query$ExtensionUpdateCount(
          fetchPolicy: FetchPolicy.networkOnly,
        ),
      )
      .getData((data) => data.extensions.totalCount)
      .then((value) => value ?? 0);

  /// Fires when the stores' newer list is saved after a list was shown
  /// from the saved one.
  Stream<void> get storesRefreshed => _storesAnswered.stream;

  /// The server's saved list at once, while the server asks its stores in
  /// the background (at most every [_storesFresh]); their answer replaces it
  /// through [storesRefreshed]. Waits for the stores only when nothing is
  /// saved yet or the person pulled to refresh.
  Future<List<Extension>?> getExtensionListStream() async {
    final forced = _storesForced[client] ?? false;
    _storesForced[client] = null;
    final asked = _storesAskedAt[client];
    if (!forced &&
        asked != null &&
        DateTime.now().difference(asked) < _storesFresh) {
      return _savedExtensionList();
    }
    _storesAskedAt[client] = DateTime.now();
    if (forced) return _askStores();
    final List<Extension>? saved;
    try {
      saved = await _savedExtensionList();
    } catch (_) {
      _storesAskedAt[client] = null;
      rethrow;
    }
    if (saved == null || saved.isEmpty) return _askStores();
    unawaited(
      _askStores().then(
        (_) => _storesAnswered.add(null),
        onError: (Object _) {},
      ),
    );
    return saved;
  }

  // Neither list goes into the GraphQL cache: nothing reads extensions from
  // it, and storing thousands of them held up the screen.
  Future<List<Extension>?> _savedExtensionList() => client
      .query$SavedExtensionListStore(
        Options$Query$SavedExtensionListStore(fetchPolicy: FetchPolicy.noCache),
      )
      .getData(
        (data) => data.extensions.nodes.map(extensionFromStoreDto).toList(),
      );

  Future<List<Extension>?> _askStores() async {
    _storesAskedAt[client] = DateTime.now();
    try {
      return await client
          .mutate$FetchExtensionListStore(
            Options$Mutation$FetchExtensionListStore(
              fetchPolicy: FetchPolicy.noCache,
            ),
          )
          .getData(
            (data) => data.fetchExtensions?.extensions
                .map(extensionFromStoreDto)
                .toList(),
          );
    } catch (_) {
      _storesAskedAt[client] = null;
      rethrow;
    }
  }
}

@riverpod
ExtensionRepository extensionRepository(Ref ref) =>
    // Local mode: this iPhone's extensions and stores.
    ref.watch(localLibraryActiveProvider)
    ? LocalBrowseExtensionRepository(ref, ref.watch(graphQlClientProvider))
    : ExtensionRepository(
        ref.watch(graphQlClientProvider),
        permissions: ref.watch(accountPermissionGuardProvider),
      );
