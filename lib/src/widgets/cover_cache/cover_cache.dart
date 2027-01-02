// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';

import '../../constants/endpoints.dart';
import '../../constants/enum.dart';
import '../../features/auth/data/auth_credentials_store.dart';
import '../../features/settings/data/server_connection/server_port.dart';
import '../../features/settings/data/server_connection/server_url.dart';
import '../../global_providers/global_providers.dart';
import 'cover_cache_manager_stub.dart'
    if (dart.library.io) 'cover_cache_manager_io.dart';

part 'cover_cache.g.dart';

/// Comes before the version in a cover's cache key.
const coverVersionMark = '#cover-';

/// Goes up when the covers on the device are cleared.
int coverCacheClears = 0;

final _imageCacheSessions = Expando<String>();

String accountImageCacheKey(
  String url, {
  required AuthType? authType,
  required AuthCredentialsStore store,
  required AuthCredentialsState? credentials,
  String? coverVersion,
}) {
  // A changed server cover gets a new key and downloads; an unchanged one keeps its key.
  final versionSuffix = (coverVersion == null || coverVersion.isEmpty)
      ? ''
      : '$coverVersionMark$coverVersion';
  if (authType != AuthType.uiLogin) return '$url$versionSuffix';
  final uri = Uri.tryParse(url);
  if (uri != null && uri.queryParameters.containsKey('token')) {
    final query = Map<String, dynamic>.from(uri.queryParametersAll)
      ..remove('token');
    url = uri.replace(queryParameters: query).toString();
    if (query.isEmpty) url = url.replaceFirst('?', '');
  }
  final binding = credentials?.accountBinding;
  if (!store.sessionChanging && binding != null) {
    return 'kuchie-image:account:${Uri.encodeComponent(binding.catalogId)}/$url$versionSuffix';
  }
  final session = _imageCacheSessions[store] ??= const Uuid().v4();
  return 'kuchie-image:session:$session:${store.sessionEpoch}/$url$versionSuffix';
}

/// Native covers are durable; web memory caches rotate with endpoint credentials.
@Riverpod(keepAlive: true)
CacheManager coverCacheManager(Ref ref) {
  if (!kIsWeb) return createCoverCacheManager();
  final serverUrl = Endpoints.baseApi(
    baseUrl: ref.watch(serverUrlProvider),
    port: ref.watch(serverPortProvider),
    addPort: ref.watch(serverPortToggleProvider) ?? false,
    appendApiToUrl: false,
  );
  final uri = Uri.tryParse(serverUrl);
  final hasHttpOrigin =
      uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;
  final manager = createCoverCacheManager(
    serverOrigin: hasHttpOrigin ? uri.origin : null,
  );
  ref.onDispose(manager.dispose);
  return manager;
}

final serverPageCacheManagerProvider = Provider<CacheManager>(
  (ref) => kIsWeb
      ? ref.watch(coverCacheManagerProvider)
      : createServerPageCacheManager(),
);

/// How often Refresh library covers ran on the server. Each run gives the
/// server's covers a new cache key, so they download again while the old ones
/// stay up.
class CoverRefreshes extends Notifier<int> {
  static const _key = 'coverRefreshes';

  @override
  int build() => ref.watch(sharedPreferencesProvider).getInt(_key) ?? 0;

  Future<void> add() async {
    state++;
    await ref.read(sharedPreferencesProvider).setInt(_key, state);
  }
}

final coverRefreshesProvider = NotifierProvider<CoverRefreshes, int>(
  CoverRefreshes.new,
);

/// [version] after [refreshes] runs of Refresh library covers.
String? refreshedCoverVersion(String path, String? version, int refreshes) =>
    refreshes > 0 && path.contains('/thumbnail')
    ? '${version ?? ''}.$refreshes'
    : version;

bool isCoverImagePath(String path) =>
    path.contains('/thumbnail') || path.contains('/extension/icon/');
