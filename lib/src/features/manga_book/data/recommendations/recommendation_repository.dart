// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../constants/enum.dart';
import '../../../../global_providers/global_providers.dart';
import '../../../auth/data/auth_credentials_store.dart';
import '../../../local_collection/data/local_library_bridge.dart';
import '../../../offline/data/offline_server_identity_repository.dart';
import '../../../settings/data/server_connection/server_url.dart';
import '../../../settings/presentation/appearance/widgets/show_recommendations/show_recommendations_tile.dart';
import '../../../tracking/controller/manga_track_records_controller.dart';
import '../../../tracking/data/graphql/__generated__/query.graphql.dart';
import '../../../tracking/data/tracker_repository.dart';
import '../../domain/manga/manga_model.dart';
import '../../presentation/manga_details/controller/manga_details_controller.dart';
import 'providers/anilist_provider.dart';
import 'providers/comick_provider.dart';
import 'providers/mangadex_provider.dart';
import 'providers/mangaupdates_provider.dart';
import 'providers/myanimelist_provider.dart';
import 'recommendation_provider.dart';

part 'recommendation_repository.g.dart';

const _allProviders = <RecommendationProvider>[
  AnilistProvider(),
  MangaUpdatesCommunityProvider(),
  MangaUpdatesSimilarProvider(),
  MyAnimeListProvider(),
  MangaDexProvider(),
  ComickProvider(),
];

/// Every source this build can ask, in the order settings list them.
List<RecommendationProvider> get recommendationSources => [
  for (final p in _allProviders)
    if ((!kIsWeb || p.supportsWeb) && p.available) p,
];

Duration? _noRecommendationRetry(int retryCount, Object error) => null;

/// Shared recommendation context and applicable providers for [mangaId].
@Riverpod(retry: _noRecommendationRetry)
Future<({RecommendationContext ctx, List<RecommendationProvider> providers})?>
recommendationSetup(Ref ref, int mangaId) async {
  final manga = await ref.watch(mangaWithIdProvider(mangaId: mangaId).future);
  final title = manga?.title;
  if (manga == null || manga.isDocument || title == null || title.isEmpty) {
    return null;
  }

  final remoteIdByTracker = <String, String>{};
  try {
    final trackers = await ref.watch(trackersProvider.future);
    // Without trackers (always so in Local mode) there are no records to read.
    final records = trackers.isEmpty
        ? const <Fragment$TrackRecordDto>[]
        : await ref.watch(mangaTrackRecordsProvider(mangaId: mangaId).future);
    final nameById = {for (final t in trackers) t.id: t.name.toLowerCase()};
    for (final rec in records) {
      final name = nameById[rec.trackerId];
      if (name != null) remoteIdByTracker[name] = rec.remoteId;
    }
  } catch (_) {
    // The title alone finds suggestions as well.
  }

  // Sources the user switched off are never asked.
  final off = ref.watch(disabledRecommendationSourcesProvider) ?? const [];
  final client = http.Client();
  ref.onDispose(client.close);
  final ctx = RecommendationContext(
    title: title,
    remoteIdByTracker: remoteIdByTracker,
    sourceName: manga.source?.name ?? '',
    mangaUrl: manga.url,
    client: client,
  );
  return (
    ctx: ctx,
    providers: [
      for (final p in _allProviders)
        if (!off.contains(p.key) && appliesOnPlatform(p, ctx)) p,
    ],
  );
}

/// Flattens and deduplicates recommendations from all applicable providers.
@riverpod
AsyncValue<List<Recommendation>> mangaRecommendations(Ref ref, int mangaId) {
  final setup = ref.watch(recommendationSetupProvider(mangaId));
  if (setup.isLoading) return const AsyncLoading();
  if (setup.hasError) return AsyncError(setup.error!, setup.stackTrace!);
  final context = setup.value;
  if (context == null) return const AsyncData([]);
  final results = [
    for (final provider in context.providers)
      ref.watch(providerRecommendationsProvider(mangaId, provider.key)),
  ];
  final seen = <String>{};
  final recommendations = [
    for (final result in results)
      for (final recommendation in result.value ?? const <Recommendation>[])
        if (seen.add(recommendation.sourceUrl ?? recommendation.title))
          recommendation,
  ];
  if (recommendations.isEmpty && results.any((result) => result.isLoading)) {
    return const AsyncLoading();
  }
  if (recommendations.isEmpty &&
      results.isNotEmpty &&
      results.every((result) => result.hasError)) {
    final failures = [
      for (var i = 0; i < results.length; i++)
        RecommendationProviderFailure(
          context.providers[i].name,
          results[i].error!,
        ),
    ];
    final failed = results.firstWhere((result) => result.hasError);
    return AsyncError(RecommendationAllFailed(failures), failed.stackTrace!);
  }
  return AsyncData(recommendations);
}

/// Whose results a cached list belongs to, or null while that is unknown.
Future<List<Object?>?> _serverCacheScope(Ref ref) async {
  final authType = ref.watch(authTypeKeyProvider) ?? AuthType.none;
  final address = Uri.parse(ref.watch(currentServerAddressProvider));
  final path =
      Uri.tryParse(ref.watch(serverUrlProvider) ?? '')?.normalizePath().path ??
      '';
  final server = Uri(
    scheme: address.scheme,
    host: address.host,
    port: address.port,
    path: path.replaceFirst(RegExp(r'/+$'), ''),
  ).toString();
  final binding = authType == AuthType.uiLogin
      ? (await ref.watch(authCredentialsStoreProvider.future)).accountBinding
      : null;
  return authType == AuthType.uiLogin
      ? binding == null
            ? null
            : ['catalog', binding.catalogId, binding.userId]
      : ['server', server, authType.name];
}

/// Caches successful results so a later failure serves the last successful list.
@Riverpod(retry: _noRecommendationRetry)
Future<List<Recommendation>> providerRecommendations(
  Ref ref,
  int mangaId,
  String providerKey,
) async {
  final scope = ref.watch(localLibraryActiveProvider)
      ? const ['local']
      : await _serverCacheScope(ref);
  final setup = await ref.watch(recommendationSetupProvider(mangaId).future);
  if (setup == null) return const [];
  final provider = setup.providers.firstWhere((p) => p.key == providerKey);
  final prefs = ref.read(sharedPreferencesProvider);
  final lookupId = provider is TrackerRecommendationProvider
      ? setup.ctx.remoteIdByTracker[provider.trackerKey]
      : null;
  final cacheKey = scope == null
      ? null
      : 'recsCache:v3:${jsonEncode([scope, mangaId, setup.ctx.title, providerKey, lookupId])}';
  try {
    final recs = await provider
        .fetch(setup.ctx)
        .timeout(const Duration(seconds: 30));
    final seen = <String>{};
    final deduped = [
      for (final r in recs)
        if (seen.add(r.sourceUrl ?? r.title)) r,
    ];
    if (deduped.isNotEmpty && cacheKey != null) {
      await prefs.setString(
        cacheKey,
        jsonEncode([for (final r in deduped) r.toJson()]),
      );
    }
    return deduped;
  } catch (_) {
    final cached = cacheKey == null ? null : prefs.getString(cacheKey);
    if (cached != null) {
      return [
        for (final j in jsonDecode(cached) as List)
          Recommendation.fromJson(j as Map<String, dynamic>),
      ];
    }
    rethrow;
  }
}
