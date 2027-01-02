// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cached_network_image_platform_interface/cached_network_image_platform_interface.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_sizes.dart';
import '../constants/endpoints.dart';
import '../constants/enum.dart';
import '../features/auth/data/auth_coordinator.dart';
import '../features/auth/data/auth_credentials_store.dart';
import '../features/auth/data/custom_headers_store.dart';
import '../features/local_collection/data/local_library_bridge.dart';
import '../features/manga_book/presentation/reader/crop/cropped_image_provider.dart';
import '../features/manga_book/presentation/reader/widgets/reader_page_loader.dart';
import '../features/offline/data/offline_image_provider.dart';
import '../features/offline/data/server_reachability.dart';
import '../features/settings/data/server_connection/basic_auth_credentials.dart';
import '../features/settings/data/server_connection/server_port.dart';
import '../features/settings/data/server_connection/server_url.dart';
import '../features/sync/controller/server_mode.dart';
import '../global_providers/global_providers.dart';
import '../utils/extensions/custom_extensions.dart';
import '../utils/hooks/debounced_hook.dart';
import '../utils/misc/app_utils.dart';
import '../utils/motion/reduce_motion.dart';
import '../utils/network/graphql_errors.dart';
import '../utils/page_decode_cap.dart';
import '../utils/texture_limit.dart';
import 'cover_cache/cover_cache.dart';
import 'custom_circular_progress_indicator.dart';

Future<bool> reloadServerImage({
  required Iterable<String> cacheKeys,
  required bool Function() isCurrentSession,
  required Future<void> Function(String) evict,
  required Future<void> Function() refresh,
}) async {
  for (final key in cacheKeys) {
    if (!isCurrentSession()) return false;
    try {
      await evict(key);
    } catch (_) {}
  }
  if (!isCurrentSession()) return false;
  try {
    await refresh();
  } catch (_) {}
  return isCurrentSession();
}

/// How each reader page that failed loads again, Server and Local alike.
final failedReaderPageReloadsProvider = Provider<Set<Future<void> Function()>>(
  _reloadsOnceBack,
);

/// The same for covers, which have no Retry to tap.
final failedCoverReloadsProvider = Provider<Set<Future<void> Function()>>(
  _reloadsOnceBack,
);

/// What failed tries again by itself once the network, the server or Kuchie
/// itself is back.
Set<Future<void> Function()> _reloadsOnceBack(Ref ref) {
  final reloads = <Future<void> Function()>{};
  var offline = false;
  final subscription = Connectivity().onConnectivityChanged.listen(
    (results) {
      final online = results.any((r) => r != ConnectivityResult.none);
      if (online && offline) unawaited(_reloadAll(reloads));
      offline = !online;
    },
    // No connectivity plugin (tests, some hosts): Retry still works.
    onError: (Object _) {},
  );
  ref.onDispose(subscription.cancel);
  ref.listen(serverUnreachableProvider, (was, unreachable) {
    if (was == true && !unreachable) unawaited(_reloadAll(reloads));
  });
  ref.listen(serverReturnsProvider, (_, _) => unawaited(_reloadAll(reloads)));
  Timer? woke;
  final lifecycle = AppLifecycleListener(
    onShow: () {
      woke?.cancel();
      // The network is a moment behind the screen.
      woke = Timer(
        const Duration(seconds: 1),
        () => unawaited(_reloadAll(reloads)),
      );
    },
  );
  ref.onDispose(() {
    woke?.cancel();
    lifecycle.dispose();
  });
  return reloads;
}

Future<void> _reloadAll(Set<Future<void> Function()> reloads) async {
  await Future.wait([
    for (final reload in {...reloads}) reload().catchError((Object _) {}),
  ]);
}

/// Tries every failed reader page again, as the Retry under any of them does.
Future<void> retryFailedReaderPages(WidgetRef ref) =>
    _reloadAll(ref.read(failedReaderPageReloadsProvider));

final _trailingSlashes = RegExp(r'/+$');
final _leadingSlashes = RegExp(r'^/+');

/// Join server-relative paths without duplicating /api/v1; blank paths return '' and must not be fetched.
String serverFileUrl({
  required String path,
  required String? baseUrl,
  required int? port,
  required bool addPort,
  required bool appendApiToUrl,
}) {
  if (path.isEmpty) return '';
  if (path.startsWith('http://') ||
      path.startsWith('https://') ||
      path.startsWith('file://')) {
    return path;
  }

  final hasApiPrefix = path.startsWith('/api/') || path.startsWith('api/');
  final origin = Endpoints.baseApi(
    baseUrl: baseUrl,
    port: port,
    addPort: addPort,
    appendApiToUrl: appendApiToUrl && !hasApiPrefix,
  );

  final root = origin.replaceAll(_trailingSlashes, '');
  final relative = path.replaceAll(_leadingSlashes, '');
  return '$root/$relative';
}

/// Web uses URL tokens to avoid CORS preflights; native uses headers to keep tokens out of logs/cache keys.
const bool kImageTokenInUrl = kIsWeb;

/// Add Authorization unless this platform carries tokens in image URLs.
Map<String, String>? withUiLoginImageAuth(
  Map<String, String>? headers,
  String? token,
) {
  if (kImageTokenInUrl || token == null || token.isEmpty) return headers;
  return {...?headers, 'Authorization': 'Bearer $token'};
}

String uiLoginImageUrl(String url, String? token) =>
    kImageTokenInUrl ? appendUiLoginToken(url, token) : url;

/// External browsers require URL tokens; the token remains in history until expiry.
String serverImageBrowserUrl(WidgetRef ref, String fetchUrl) {
  if (kImageTokenInUrl || ref.read(authTypeKeyProvider) != AuthType.uiLogin) {
    return fetchUrl;
  }
  return appendUiLoginTokenToWebUrl(
    fetchUrl,
    ref.read(authCredentialsStoreProvider).value?.uiAccessToken,
  );
}

/// Only web addresses may receive tokens; file URLs must never pass credentials to an OS opener.
String appendUiLoginTokenToWebUrl(String url, String? token) {
  final scheme = Uri.tryParse(url)?.scheme;
  return scheme == 'http' || scheme == 'https'
      ? appendUiLoginToken(url, token)
      : url;
}

/// Add the token query parameter accepted by Suwayomi when clients cannot send headers.
String appendUiLoginToken(String url, String? token) {
  if (url.isEmpty || token == null || token.isEmpty) return url;
  final hasQuery = Uri.tryParse(url)?.hasQuery ?? url.contains('?');
  final separator = hasQuery ? '&' : '?';
  return '$url${separator}token=${Uri.encodeQueryComponent(token)}';
}

/// Absolute http(s) URL hosted anywhere but the configured server; those load
/// with no server credentials, so an unparsable server matches nothing.
bool isExternalImageUrl({
  required String imageUrl,
  required String? baseUrl,
  required int? port,
  required bool addPort,
}) {
  final uri = Uri.tryParse(imageUrl);
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.host.isEmpty) {
    return false;
  }
  final server = Uri.tryParse(
    Endpoints.baseApi(
      baseUrl: baseUrl,
      port: port,
      addPort: addPort,
      appendApiToUrl: false,
    ),
  );
  if (server == null ||
      (server.scheme != 'http' && server.scheme != 'https') ||
      server.host.isEmpty) {
    return true;
  }
  return uri.origin != server.origin;
}

/// What stands in for the cover of a series: many documents have none, which
/// is not an error.
IconData noCoverIcon({required bool isDocument}) =>
    isDocument ? FluentIcons.book_24_regular : FluentIcons.image_off_24_regular;

class ServerImage extends HookConsumerWidget {
  const ServerImage({
    super.key,
    required this.imageUrl,
    this.size,
    this.fit,
    this.appendApiToUrl = false,
    this.progressIndicatorBuilder,
    this.progressRetryBuilder,
    this.imageBuilder,
    this.wrapper,
    this.showReloadButton = false,
    this.localFilePath,
    this.cropBorders = false,
    this.memCacheWidth,
    this.memCacheHeight,
    this.decodeCap,
    this.fallbackImageUrl,
    this.coverVersion,
    this.fallbackCoverVersion,
    this.beforeRefresh = false,
    this.showNoImage = true,
    this.noImageIcon = FluentIcons.image_off_24_regular,
  });

  final String? localFilePath;

  final String imageUrl;

  final String? fallbackImageUrl;
  final String? coverVersion;

  /// Version for [fallbackImageUrl]; the primary [coverVersion] is null for custom covers.
  final String? fallbackCoverVersion;

  /// Shows the cover kept from before the last Refresh library covers.
  final bool beforeRefresh;

  /// False leaves a missing image blank, for a backdrop behind the cover.
  final bool showNoImage;

  /// Stands in for a missing image.
  final IconData noImageIcon;
  final Size? size;
  final BoxFit? fit;
  final bool appendApiToUrl;
  final Widget Function(BuildContext, String, DownloadProgress)?
  progressIndicatorBuilder;

  /// Like [progressIndicatorBuilder], with a callback that starts the fetch
  /// again, for a loading page that offers a retry once it times out.
  final Widget Function(BuildContext, DownloadProgress, VoidCallback retry)?
  progressRetryBuilder;
  // Invoked only after loading, so callers can measure the rendered image.
  final Widget Function(BuildContext, ImageProvider)? imageBuilder;
  final Widget Function(Widget child)? wrapper;
  final bool showReloadButton;

  /// Crop before the imageBuilder transform; no-op on web.
  final bool cropBorders;

  /// Display-pixel decode size (logical × DPR); one dimension preserves aspect ratio.
  final int? memCacheWidth;
  final int? memCacheHeight;

  /// Limits a reader page's decoded size, unless [memCacheWidth] or
  /// [memCacheHeight] already sets it.
  final PageDecodeCap? decodeCap;

  ImageProvider _capDecode(ImageProvider base, int? width, int? height) {
    final cap = decodeCap;
    final capped = width != null || height != null
        ? ResizeImage(base, width: width, height: height)
        : cap != null
        ? CappedPageImageProvider(base, cap)
        : base;
    return TextureLimitedImageProvider(capped);
  }

  /// Takes the room the image would, so a row without one stays in line.
  Widget _noImage(BuildContext context) {
    final box = size;
    if (!showNoImage) {
      return box != null && box.isFinite
          ? SizedBox.fromSize(size: box)
          : const SizedBox.shrink();
    }
    final icon = Icon(
      noImageIcon,
      size: box == null ? null : math.min(24, box.shortestSide),
      color: context.theme.colorScheme.onSurfaceVariant,
    );
    return box != null && box.isFinite
        ? SizedBox.fromSize(size: box, child: icon)
        : icon;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = useState(UniqueKey());
    final shownUrl = useRef<String?>(null);
    final failed = useRef(false);
    final reload = useRef<Future<void> Function()?>(null);
    // Reader pages that fail (a busy source, a dropped connection) usually
    // load the next time: they try again by themselves before asking.
    final autoRetries = useState(0);
    final askedServer = useRef(false);
    final reloads =
        imageUrl.isNotEmpty &&
            localFilePath == null &&
            !imageUrl.startsWith('file:')
        ? ref.watch(
            showReloadButton
                ? failedReaderPageReloadsProvider
                : failedCoverReloadsProvider,
          )
        : null;
    useEffect(() {
      Future<void> retry() async {
        if (failed.value) await reload.value?.call();
      }

      reloads?.add(retry);
      return () => reloads?.remove(retry);
    }, [reloads, showReloadButton]);
    // A fixed-size thumbnail without an explicit cap decodes at its display
    // size, not the cover's full resolution: the longer side times the pixel
    // ratio, so BoxFit.cover still fills it sharply.
    final box = size;
    final derivedWidth =
        memCacheWidth == null &&
            memCacheHeight == null &&
            imageBuilder == null &&
            box != null &&
            box.isFinite &&
            !box.isEmpty
        ? (math.max(box.width, box.height) *
                  (MediaQuery.maybeDevicePixelRatioOf(context) ?? 1))
              .ceil()
        : null;
    // Debounce window-driven decode sizes to avoid eviction/re-decoding on every resize frame.
    final int? cacheWidth = useSettled(
      memCacheWidth ?? derivedWidth,
      const Duration(milliseconds: 250),
    );
    final int? cacheHeight = useSettled(
      memCacheHeight,
      const Duration(milliseconds: 250),
    );

    // CroppedImageProvider applies its own decode cap; wrapping it in ResizeImage has no effect.
    Widget renderCrop(ImageProvider provider) {
      if (imageBuilder != null) {
        return AppUtils.wrapOn(wrapper, imageBuilder!(context, provider));
      }
      return AppUtils.wrapOn(
        wrapper,
        Image(
          image: provider,
          width: size?.width,
          height: size?.height,
          fit: fit ?? BoxFit.cover,
          frameBuilder: (ctx, child, frame, wasSync) =>
              frame != null ? child : const CenterKuchieShimmerIndicator(),
          errorBuilder: (ctx, error, stack) =>
              AppUtils.wrapOn(wrapper, _noImage(ctx)),
        ),
      );
    }

    final wantCrop = cropBorders && !kIsWeb;

    // Resolve local pages before auth/provider reads so offline images need no network or token subscriptions.
    final localPath =
        localFilePath ??
        (imageUrl.startsWith('file:')
            ? Uri.parse(imageUrl).toFilePath()
            : null);
    if (localPath != null) {
      if (wantCrop) {
        return renderCrop(
          CroppedImageProvider(
            fetchUrl: imageUrl,
            cacheKey: localPath,
            localPath: localPath,
            targetWidth: cacheWidth,
            targetHeight: cacheHeight,
            decodeCap: decodeCap,
          ),
        );
      }
      final provider = _capDecode(
        offlineImageProvider(localPath),
        cacheWidth,
        cacheHeight,
      );
      if (imageBuilder != null) {
        return AppUtils.wrapOn(wrapper, imageBuilder!(context, provider));
      }
      return AppUtils.wrapOn(
        wrapper,
        Image(
          image: provider,
          height: size?.height,
          width: size?.width,
          fit: fit ?? BoxFit.cover,
          errorBuilder: (context, error, stackTrace) =>
              AppUtils.wrapOn(wrapper, _noImage(context)),
        ),
      );
    }

    // An empty image path hits the origin's WebUI HTML instead of an image.
    if (imageUrl.isEmpty) {
      return AppUtils.wrapOn(wrapper, _noImage(context));
    }

    final authType = ref.watch(authTypeKeyProvider);
    final basicToken = ref.watch(credentialsProvider).value;

    // Token refresh must not rebuild cached reader images.
    final simpleCookieHeader = ref.watch(
      authCredentialsStoreProvider.select(
        (async) => async.value?.simpleLoginCookieHeader,
      ),
    );
    ref.watch(
      authCredentialsStoreProvider.select(
        (value) => (
          value.value?.accountBinding?.catalogId,
          value.value?.sessionEpoch,
          value.value?.sessionChanging,
        ),
      ),
    );
    final credentials = ref.read(authCredentialsStoreProvider).value;
    final uiAccessTokenSnapshot = credentials?.uiAccessToken;

    final serverUrl = ref.watch(serverUrlProvider);
    final serverPort = ref.watch(serverPortProvider);
    final serverAddPort = ref.watch(serverPortToggleProvider).ifNull();
    final external = isExternalImageUrl(
      imageUrl: imageUrl,
      baseUrl: serverUrl,
      port: serverPort,
      addPort: serverAddPort,
    );

    final baseApi = serverFileUrl(
      path: imageUrl,
      baseUrl: serverUrl,
      port: serverPort,
      addPort: serverAddPort,
      appendApiToUrl: appendApiToUrl,
    );

    final refreshes =
        ref.watch(coverRefreshesProvider) - (beforeRefresh ? 1 : 0);

    // External covers cache under their own URL and carry no server credentials.
    final serverCacheKey = accountImageCacheKey(
      baseApi,
      authType: authType,
      store: ref.read(authCredentialsStoreProvider.notifier),
      credentials: credentials,
      coverVersion: refreshedCoverVersion(imageUrl, coverVersion, refreshes),
    );
    final cacheKey = external ? baseApi : serverCacheKey;

    Map<String, String>? httpHeaders;
    final requestAuthType = external ? null : authType;
    if (requestAuthType == AuthType.basic && basicToken != null) {
      httpHeaders = {"Authorization": basicToken};
    } else if (requestAuthType == AuthType.simpleLogin) {
      httpHeaders = simpleCookieHeader;
    }
    final customHeaders =
        ref.watch(customHttpHeadersProvider).value ?? const {};
    if (!external && customHeaders.isNotEmpty) {
      httpHeaders = applyCustomHeaders(
        Map<String, String>.from(httpHeaders ?? const {}),
        customHeaders,
      );
    }

    final uiToken = !external && authType == AuthType.uiLogin
        ? uiAccessTokenSnapshot
        : null;
    httpHeaders = withUiLoginImageAuth(httpHeaders, uiToken);
    // Local mode: a source's covers may need its own headers.
    final sourceHeaders = external ? localImageHeaders[imageUrl] : null;
    if (sourceHeaders != null) {
      httpHeaders = {...?httpHeaders, ...sourceHeaders};
    }
    final fetchUrl = uiLoginImageUrl(baseApi, uiToken);

    final cover = isCoverImagePath(imageUrl) || external;
    final cacheManager = cover
        ? ref.watch(coverCacheManagerProvider)
        : ref.watch(serverPageCacheManagerProvider);

    // A refreshed series gets a new cover version, so the cover downloads
    // again. Until it arrives, the previous version (already cached) stays
    // up instead of a placeholder.
    final shownKey = useRef<String?>(null);
    final previousKey = useRef<String?>(null);
    if (shownKey.value != cacheKey) {
      previousKey.value = cover && imageUrl == shownUrl.value
          ? shownKey.value
          : null;
      shownKey.value = cacheKey;
      shownUrl.value = imageUrl;
    }
    final staleKey = previousKey.value;

    // Delay shimmer so quick cache re-decodes do not flash a placeholder.
    final Widget defaultIndicator = staleKey != null && imageBuilder != null
        ? Builder(
            builder: (context) => imageBuilder!(
              context,
              _capDecode(
                CachedNetworkImageProvider(
                  fetchUrl,
                  cacheKey: staleKey,
                  cacheManager: cacheManager,
                  headers: httpHeaders,
                ),
                cacheWidth,
                cacheHeight,
              ),
            ),
          )
        : staleKey != null
        ? Image(
            image: ResizeImage.resizeIfNeeded(
              cacheWidth,
              cacheHeight,
              CachedNetworkImageProvider(
                fetchUrl,
                cacheKey: staleKey,
                cacheManager: cacheManager,
                headers: httpHeaders,
              ),
            ),
            width: size?.width,
            height: size?.height,
            fit: fit ?? BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => const DelayedShimmer(),
          )
        : cover
        ? const DelayedShimmer()
        : const CenterKuchieShimmerIndicator();
    finalProgressIndicatorBuilder(
      BuildContext context,
      String url,
      DownloadProgress progress,
    ) => AppUtils.wrapOn(
      wrapper,
      progressRetryBuilder?.call(
            context,
            progress,
            () => unawaited(reload.value?.call()),
          ) ??
          progressIndicatorBuilder?.call(context, url, progress) ??
          defaultIndicator,
    );

    // Not downloading, or not any more: the same sign, in the same room.
    Widget waiting(BuildContext context) =>
        progressRetryBuilder?.call(
          context,
          DownloadProgress(fetchUrl, null, 0),
          () => unawaited(reload.value?.call()),
        ) ??
        defaultIndicator;

    final reloadStore = ref.read(authCredentialsStoreProvider.notifier);
    final reloadEpoch = reloadStore.sessionEpoch;
    bool canReload() =>
        context.mounted &&
        !reloadStore.sessionChanging &&
        reloadStore.sessionEpoch == reloadEpoch;

    reload.value = () async {
      final ready = await reloadServerImage(
        cacheKeys: {cacheKey},
        isCurrentSession: canReload,
        evict: cacheManager.removeFile,
        refresh: () async {
          await ref
              .read(authCoordinatorProvider.notifier)
              .refreshUiAccessTokenIfDue(
                gqlClient: ref.read(unauthenticatedGraphQlClientProvider),
                trigger: 'image-reload',
              );
        },
      );
      if (ready && canReload()) {
        failed.value = false;
        key.value = UniqueKey();
      }
    };

    Widget errorWidget(BuildContext context, String url, Object error) {
      failed.value = true;
      // A list on screen may ask for nothing but its covers.
      if (cover &&
          !external &&
          !askedServer.value &&
          isConnectionError(error)) {
        askedServer.value = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) {
            ref.read(unansweredRequestsProvider.notifier).mark();
          }
        });
      }
      // Its source is gone: the cover from before the refresh stays.
      if (refreshes > 0 &&
          !beforeRefresh &&
          !external &&
          imageUrl.contains('/thumbnail')) {
        return AppUtils.wrapOn(
          wrapper,
          ServerImage(
            imageUrl: imageUrl,
            size: size,
            fit: fit,
            memCacheWidth: cacheWidth,
            memCacheHeight: cacheHeight,
            fallbackImageUrl: fallbackImageUrl,
            coverVersion: coverVersion,
            fallbackCoverVersion: fallbackCoverVersion,
            beforeRefresh: true,
            showNoImage: showNoImage,
            imageBuilder: imageBuilder,
          ),
        );
      }
      // Covers warmed before versioned keys existed sit under the unversioned
      // key, so a failed versioned fetch draws that entry instead of an error.
      if (coverVersion != null && !external) {
        return AppUtils.wrapOn(
          wrapper,
          ServerImage(
            imageUrl: imageUrl,
            size: size,
            fit: fit,
            memCacheWidth: cacheWidth,
            memCacheHeight: cacheHeight,
            beforeRefresh: beforeRefresh,
            showNoImage: showNoImage,
            imageBuilder: imageBuilder,
          ),
        );
      }
      final fallback = fallbackImageUrl;
      if (fallback != null && fallback.isNotEmpty && fallback != imageUrl) {
        return AppUtils.wrapOn(
          wrapper,
          ServerImage(
            imageUrl: fallback,
            size: size,
            fit: fit,
            memCacheWidth: cacheWidth,
            memCacheHeight: cacheHeight,
            coverVersion: fallbackCoverVersion ?? coverVersion,
            showNoImage: showNoImage,
            imageBuilder: imageBuilder,
          ),
        );
      }
      if (showReloadButton && autoRetries.value < _autoPageRetries) {
        return AppUtils.wrapOn(
          wrapper,
          _AutoRetry(
            attempt: autoRetries.value,
            loading: waiting(context),
            onRetry: () {
              autoRetries.value++;
              unawaited(reload.value?.call());
            },
          ),
        );
      }
      if (showReloadButton) {
        return AppUtils.wrapOn(
          wrapper,
          _FailedPage(
            // A server that fell silent is asked until it answers: its pages
            // then load by themselves.
            onServerAnswers:
                external || askedServer.value || !isConnectionError(error)
                ? null
                : () {
                    askedServer.value = true;
                    unawaited(reload.value?.call());
                  },
          ),
        );
      } else {
        return AppUtils.wrapOn(wrapper, _noImage(context));
      }
    }

    // Some cover hosts send no CORS headers, so byte fetches fail on web.
    if (external && kIsWeb) {
      if (imageBuilder != null) {
        return AppUtils.wrapOn(
          wrapper,
          imageBuilder!(
            context,
            NetworkImage(
              fetchUrl,
              webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
            ),
          ),
        );
      }
      return AppUtils.wrapOn(
        wrapper,
        Image.network(
          fetchUrl,
          key: key.value,
          width: size?.width,
          height: size?.height,
          fit: fit ?? BoxFit.cover,
          webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
          frameBuilder: (ctx, child, frame, wasSync) =>
              frame != null ? child : defaultIndicator,
          errorBuilder: (ctx, error, _) => errorWidget(ctx, '', error),
        ),
      );
    }

    if (imageBuilder != null && ref.watch(textureLimitProvider).isLoading) {
      return AppUtils.wrapOn(wrapper, waiting(context));
    }

    if (wantCrop) {
      return renderCrop(
        CroppedImageProvider(
          fetchUrl: fetchUrl,
          cacheKey: cacheKey,
          cacheManager: cacheManager,
          headers: httpHeaders,
          targetWidth: cacheWidth,
          targetHeight: cacheHeight,
          decodeCap: decodeCap,
        ),
      );
    }

    if (imageBuilder != null && ref.watch(textureLimitProvider).value != null) {
      final provider = _capDecode(
        CachedNetworkImageProvider(
          fetchUrl,
          cacheKey: cacheKey,
          cacheManager: cacheManager,
          headers: httpHeaders,
        ),
        cacheWidth,
        cacheHeight,
      );
      return AppUtils.wrapOn(
        wrapper,
        Image(
          key: key.value,
          image: provider,
          frameBuilder: (ctx, child, frame, wasSync) =>
              frame == null ? waiting(ctx) : imageBuilder!(ctx, provider),
          errorBuilder: (ctx, error, _) => errorWidget(ctx, '', error),
        ),
      );
    }

    // cached_network_image passes imageBuilder a raw provider, so inject its decode cap here.
    final imageBuilderCapped = imageBuilder == null
        ? null
        : (BuildContext ctx, ImageProvider provider) =>
              imageBuilder!(ctx, _capDecode(provider, cacheWidth, cacheHeight));

    final fadeDuration = context.reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 150);
    // Changing managers must invalidate the widget load even if the cache key is unchanged.
    return KeyedSubtree(
      key: ValueKey(cacheManager),
      child: CachedNetworkImage(
        key: key.value,
        imageUrl: fetchUrl,
        cacheKey: cacheKey,
        height: size?.height,
        cacheManager: cacheManager,
        httpHeaders: httpHeaders,
        width: size?.width,
        fit: fit ?? BoxFit.cover,
        // Zero bypasses the package's extra second of placeholder after decoding.
        fadeOutDuration: fadeDuration,
        fadeInDuration: fadeDuration,
        memCacheWidth: imageBuilder == null ? cacheWidth : null,
        memCacheHeight: imageBuilder == null ? cacheHeight : null,
        imageRenderMethodForWeb: external && kIsWeb
            ? ImageRenderMethodForWeb.HtmlImage
            : ImageRenderMethodForWeb.HttpGet,
        progressIndicatorBuilder: finalProgressIndicatorBuilder,
        imageBuilder: imageBuilderCapped,
        errorWidget: errorWidget,
      ),
    );
  }
}

class ServerImageWithCpi extends StatelessWidget {
  const ServerImageWithCpi({
    super.key,
    required this.url,
    required this.outerSize,
    required this.innerSize,
    required this.isLoading,
  });
  final bool isLoading;
  final Size outerSize;
  final Size innerSize;
  final String url;
  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return SizedBox.fromSize(
        size: outerSize,
        child: Stack(
          alignment: AlignmentDirectional.center,
          children: [
            const Padding(
              padding: EdgeInsets.all(4.0),
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            ServerImage(
              imageUrl: url,
              size: innerSize,
              progressIndicatorBuilder: (context, url, progress) =>
                  const CenterKuchieShimmerIndicator(),
            ),
          ],
        ),
      );
    } else {
      return ServerImage(imageUrl: url, size: outerSize);
    }
  }
}

/// Share ServerImage URL/cache key/auth; localPath marks offline or file-URI bytes.
({
  String fetchUrl,
  String cacheKey,
  Map<String, String>? headers,
  String? localPath,
})
serverImageRequest(
  WidgetRef ref,
  String imageUrl, {
  bool appendApiToUrl = false,
  String? coverVersion,
}) {
  final localPath = imageUrl.startsWith('file:')
      ? Uri.parse(imageUrl).toFilePath()
      : null;
  if (localPath != null) {
    return (
      fetchUrl: imageUrl,
      cacheKey: imageUrl,
      headers: null,
      localPath: localPath,
    );
  }

  final authType = ref.read(authTypeKeyProvider);
  final basicToken = ref.read(credentialsProvider).value;
  final creds = ref.read(authCredentialsStoreProvider).value;

  final serverUrl = ref.read(serverUrlProvider);
  final serverPort = ref.read(serverPortProvider);
  final serverAddPort = ref.read(serverPortToggleProvider).ifNull();

  final rawUrl = serverFileUrl(
    path: imageUrl,
    baseUrl: serverUrl,
    port: serverPort,
    addPort: serverAddPort,
    appendApiToUrl: appendApiToUrl,
  );

  if (isExternalImageUrl(
    imageUrl: imageUrl,
    baseUrl: serverUrl,
    port: serverPort,
    addPort: serverAddPort,
  )) {
    return (fetchUrl: rawUrl, cacheKey: rawUrl, headers: null, localPath: null);
  }

  Map<String, String>? headers;
  if (authType == AuthType.basic && basicToken != null) {
    headers = {"Authorization": basicToken};
  } else if (authType == AuthType.simpleLogin) {
    headers = creds?.simpleLoginCookieHeader;
  }
  final customHeaders = ref.read(customHttpHeadersProvider).value ?? const {};
  if (customHeaders.isNotEmpty) {
    headers = applyCustomHeaders(
      Map<String, String>.from(headers ?? const {}),
      customHeaders,
    );
  }

  final uiToken = authType == AuthType.uiLogin ? creds?.uiAccessToken : null;
  headers = withUiLoginImageAuth(headers, uiToken);
  final fetchUrl = uiLoginImageUrl(rawUrl, uiToken);
  final cacheKey = accountImageCacheKey(
    rawUrl,
    authType: authType,
    store: ref.read(authCredentialsStoreProvider.notifier),
    credentials: creds,
    coverVersion: refreshedCoverVersion(
      imageUrl,
      coverVersion,
      ref.read(coverRefreshesProvider),
    ),
  );
  return (
    fetchUrl: fetchUrl,
    cacheKey: cacheKey,
    headers: headers,
    localPath: null,
  );
}

/// Matching provider without a decode cap; prefetches native resolution and reads credentials non-reactively.
ImageProvider serverPageImageProvider(
  WidgetRef ref,
  String imageUrl, {
  bool appendApiToUrl = false,
  String? coverVersion,
}) {
  final request = serverImageRequest(
    ref,
    imageUrl,
    appendApiToUrl: appendApiToUrl,
    coverVersion: coverVersion,
  );
  if (request.localPath != null) {
    return TextureLimitedImageProvider(
      offlineImageProvider(request.localPath!),
    );
  }
  final external = isExternalImageUrl(
    imageUrl: imageUrl,
    baseUrl: ref.read(serverUrlProvider),
    port: ref.read(serverPortProvider),
    addPort: ref.read(serverPortToggleProvider).ifNull(),
  );
  if (external && kIsWeb) {
    return NetworkImage(
      request.fetchUrl,
      webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
    );
  }
  return TextureLimitedNetworkImageProvider(
    request.fetchUrl,
    cacheKey: request.cacheKey,
    cacheManager: isCoverImagePath(imageUrl) || external
        ? ref.read(coverCacheManagerProvider)
        : ref.read(serverPageCacheManagerProvider),
    headers: request.headers,
    imageRenderMethodForWeb: external && kIsWeb
        ? ImageRenderMethodForWeb.HtmlImage
        : ImageRenderMethodForWeb.HttpGet,
  );
}

Future<String> serverPageFilePath(WidgetRef ref, String imageUrl) async {
  // Local mode's online pages download on demand.
  if (localPagePreparers[imageUrl] case final prepare?) {
    return (await prepare(imageUrl)).path;
  }
  final request = serverImageRequest(ref, imageUrl);
  if (request.localPath != null) return request.localPath!;
  final file = await ref
      .read(serverPageCacheManagerProvider)
      .getSingleFile(
        request.fetchUrl,
        key: request.cacheKey,
        headers: request.headers,
      );
  return file.path;
}

/// A reader page that failed for good, with its Retry.
class _FailedPage extends HookConsumerWidget {
  const _FailedPage({this.onServerAnswers});

  /// Set when the server didn't answer: called if it does after all. While
  /// it stays silent it is asked again, and [serverReturnsProvider] tells.
  final VoidCallback? onServerAnswers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    useEffect(() {
      final answers = onServerAnswers;
      if (answers == null) return null;
      unawaited(
        ref.read(serverAwayWatcherProvider).check().then((answered) {
          if (answered && context.mounted) answers();
        }),
      );
      return null;
    }, const []);
    return Padding(
      padding: KEdgeInsets.a8.size,
      child: const Center(child: ReaderPageError()),
    );
  }
}

/// How many times a reader page tries again by itself before it shows Reload.
const _autoPageRetries = 3;

/// The loading look while a failed reader page waits to try again: 1, 2 and
/// 4 seconds, so a source that is briefly busy gets room to recover.
class _AutoRetry extends HookWidget {
  const _AutoRetry({
    required this.attempt,
    required this.loading,
    required this.onRetry,
  });

  final int attempt;
  final Widget loading;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    useEffect(() {
      final timer = Timer(Duration(seconds: 1 << attempt), onRetry);
      return timer.cancel;
    }, [attempt]);
    return loading;
  }
}
