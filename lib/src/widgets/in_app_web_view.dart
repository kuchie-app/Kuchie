// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../constants/urls.dart';
import '../features/local_collection/presentation/local_ui.dart';
import '../features/manga_book/presentation/reader/translation/page_translation_service.dart';
import '../features/manga_book/presentation/reader/translation/page_translation_settings.dart';
import '../features/manga_book/presentation/reader/translation/page_translation_text.dart';
import '../global_providers/package_info.dart';
import '../routes/router_config.dart';
import '../utils/extensions/custom_extensions.dart';
import '../utils/launch_url_in_web.dart';
import '../utils/misc/toast/toast.dart';
import 'emoticons.dart';
import 'ios/route_glass_view.dart';
import 'kuchie_character_motion.dart';

const _viewType = 'kuchie/in_app_web_view';

Uri? _pageUri(String? input) {
  if (input == null) return null;
  final uri = Uri.tryParse(input.trim());
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  return uri;
}

Future<void> openInAppWebView(
  BuildContext context,
  String url, {
  String? serverWebViewUrl,
  Toast? toast,
  String? userAgent,
}) async {
  final serverUri = _pageUri(serverWebViewUrl);
  final uri = _pageUri(url) ?? serverUri;
  if (uri == null) {
    toast?.showError(context.l10n.webPageLoadFailed);
    return;
  }
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
    final navigator =
        Navigator.maybeOf(context, rootNavigator: true) ??
        rootNavigatorKey.currentState;
    if (navigator == null) {
      await launchUrlExternally(context, uri.toString(), toast);
      return;
    }
    // A sheet or dialog that closes right after asking for a link would pop
    // this page instead of itself, so the page goes on top once it is gone.
    await Future<void>.microtask(() {});
    if (!navigator.mounted) return;
    await navigator.push<void>(
      MaterialPageRoute(
        builder: (_) => _InAppWebView(
          initial: uri,
          serverWebView: serverUri == uri ? null : serverUri,
          toast: toast,
          userAgent: userAgent,
        ),
      ),
    );
    return;
  }
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    final target = serverUri ?? uri;
    final mode = await supportsLaunchMode(LaunchMode.inAppBrowserView)
        ? LaunchMode.inAppBrowserView
        : LaunchMode.inAppWebView;
    if (!context.mounted) return;
    if (await launchUrl(target, mode: mode)) return;
  }
  if (context.mounted) {
    await launchUrlExternally(context, (serverUri ?? uri).toString(), toast);
  }
}

/// Builds the Suwayomi endpoint used to manage the source's server-side cookies.
String? serverWebViewLink(String apiBase, String? sourceUrl) {
  if (sourceUrl.isBlank || apiBase.isBlank) return null;
  final base = _pageUri(apiBase);
  if (base == null) return null;
  final path = base.path.endsWith('/') ? base.path : '${base.path}/';
  return base.replace(path: '${path}webview', fragment: sourceUrl).toString();
}

class _InAppWebView extends ConsumerStatefulWidget {
  const _InAppWebView({
    required this.initial,
    this.serverWebView,
    this.toast,
    this.userAgent,
  });

  final Uri initial;
  final Uri? serverWebView;
  final Toast? toast;

  /// Sent instead of Safari's own, so cookies a site ties to the user agent
  /// (Cloudflare clearance) also work for extensions.
  final String? userAgent;

  @override
  ConsumerState<_InAppWebView> createState() => _InAppWebViewState();
}

class _InAppWebViewState extends ConsumerState<_InAppWebView> {
  MethodChannel? _channel;
  var _stateReceived = false;
  Map<String, Object?>? _chrome;
  Uri? _url;
  var _failed = false;
  String? _failure;

  /// Apple Translation (iOS 18) works here.
  var _canTranslate = false;

  Uri get _current => _url ?? widget.initial;

  @override
  void initState() {
    super.initState();
    unawaited(
      ref.read(pageTranslationCapabilitiesProvider.future).then((device) {
        if (!mounted || !device.translate) return;
        _canTranslate = true;
      }),
    );
  }

  Future<void> _onCreated(int viewId) async {
    if (!mounted) return;
    final channel = MethodChannel('$_viewType/$viewId');
    _channel = channel;
    channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'stateChanged':
          _stateReceived = true;
          _update(call.arguments);
        case 'action':
          _onAction(call.arguments as String?);
        default:
          throw MissingPluginException();
      }
    });
    final state = await channel.invokeMethod<Object?>('state');
    if (!_stateReceived) _update(state);
  }

  /// What the native bars need from Flutter: their words, the theme and the
  /// screen edges.
  Map<String, Object?> _chromeOf(BuildContext context) {
    final l10n = context.l10n;
    final padding = MediaQuery.paddingOf(context);
    return {
      'dark': Theme.of(context).brightness == Brightness.dark,
      'rtl': Directionality.of(context) == TextDirection.rtl,
      'topPadding': padding.top,
      'bottomPadding': padding.bottom,
      'serverWebView': widget.serverWebView != null,
      'labels': {
        'close': l10n.close,
        'menu': l10n.webViewPageMenu,
        'back': l10n.back,
        'share': l10n.share,
        'reload': l10n.reload,
        'stop': l10n.webViewStop,
        'openInBrowser': l10n.openInBrowser,
        'pageZoom': l10n.webViewPageZoom,
        'zoomIn': l10n.webViewZoomIn,
        'zoomOut': l10n.webViewZoomOut,
        'findOnPage': l10n.webViewFindOnPage,
        'translate': localText(
          context,
          'Translate Website…',
          'Terjemahkan Situs…',
        ),
        'showOriginal': localText(
          context,
          'Show Original',
          'Tampilkan Aslinya',
        ),
        'connection': localText(
          context,
          'Connection Security Details',
          'Detail Keamanan Koneksi',
        ),
        'connectionSecure': localText(
          context,
          'Secure Connection',
          'Koneksi Aman',
        ),
        'connectionNotSecure': localText(context, 'Not Secure', 'Tidak Aman'),
        'certificate': localText(context, 'Certificate', 'Sertifikat'),
        'certificateIssuer': localText(
          context,
          'Issued by',
          'Diterbitkan oleh',
        ),
        'requestDesktop': l10n.webViewRequestDesktop,
        'requestMobile': l10n.webViewRequestMobile,
        'siteSettings': localText(
          context,
          'Website Settings…',
          'Pengaturan Situs…',
        ),
        'siteSettingsTitle': localText(
          context,
          'Website Settings',
          'Pengaturan Situs',
        ),
        'clearData': localText(
          context,
          'Clear Website Data',
          'Hapus Data Situs',
        ),
        'clearDataNote': localText(
          context,
          'Signs you out of this site, for its extension too.',
          'Anda keluar dari situs ini, juga untuk extension-nya.',
        ),
        'dataCleared': localText(
          context,
          'Website Data Cleared',
          'Data Situs Terhapus',
        ),
        'clear': localText(context, 'Clear', 'Hapus'),
        'cancel': l10n.cancel,
        'reportIssue': localText(
          context,
          'Report Website Issue',
          'Laporkan Masalah Situs',
        ),
        'customizeMenu': localText(context, 'Customize Menu', 'Atur Menu'),
        'reset': l10n.reset,
        'openServerWebView': l10n.openServerWebView,
      },
    };
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _configure();
  }

  void _configure() {
    final chrome = _chromeOf(context);
    if (const DeepCollectionEquality().equals(_chrome, chrome)) return;
    final first = _chrome == null;
    _chrome = chrome;
    if (!first) unawaited(_channel?.invokeMethod<void>('configure', chrome));
  }

  void _update(Object? state) {
    if (!mounted || state is! Map) return;
    final url = _pageUri(state['url'] as String?);
    final failed = state['failed'] == true;
    final failure = state['failure'] as String?;
    if (url == _url && failed == _failed && failure == _failure) return;
    setState(() {
      _url = url;
      _failed = failed;
      _failure = failure;
    });
  }

  void _onAction(String? action) {
    if (!mounted) return;
    switch (action) {
      case 'close':
        Navigator.of(context).maybePop();
      case 'openInBrowser':
        _openInBrowser();
      case 'translate':
        unawaited(_translate());
      case 'reportIssue':
        unawaited(_reportIssue());
      case 'openServerWebView':
        if (widget.serverWebView case final serverUri?) {
          unawaited(
            openInAppWebView(
              context,
              serverUri.toString(),
              toast: widget.toast,
            ),
          );
        }
    }
  }

  /// Translates the texts of the page in place, the first ones first.
  Future<void> _translate() async {
    final channel = _channel;
    if (channel == null) return;
    final toast = widget.toast ?? Toast(context);
    final failed = context.l10n.errorSomethingWentWrong;
    final target = ref.read(pageTranslationTargetProvider);
    if (!_canTranslate) {
      // Before iOS 18 nothing on the device translates a page.
      final page = Uri.https('translate.google.com', '/translate', {
        'sl': 'auto',
        'tl': target,
        'u': '$_current',
      });
      await channel.invokeMethod<void>('load', '$page');
      return;
    }
    final already = localText(
      context,
      'Already in ${translationTargets[target] ?? target}',
      'Sudah dalam ${translationTargets[target] ?? target}',
    );
    try {
      final page = await channel.invokeMapMethod<String, Object?>('pageTexts');
      final texts = (page?['texts'] as List?)?.cast<String>() ?? const [];
      final language = page?['language'] as String?;
      if (texts.isEmpty) return;
      if (language == target) {
        toast.show(already);
        return;
      }
      const batch = 40;
      for (var from = 0; from < texts.length; from += batch) {
        final translated = await const PageTranslationChannel().translate(
          texts.sublist(from, math.min(from + batch, texts.length)),
          source: language,
          target: target,
        );
        if (!mounted) return;
        // Another page opened, or the original is wanted back.
        final shown = await channel.invokeMethod<bool>('setTexts', {
          'from': from,
          'texts': translated,
        });
        if (shown != true) return;
      }
    } on PlatformException {
      toast.showError(failed);
    } finally {
      if (mounted) await channel.invokeMethod<void>('translationEnded');
    }
  }

  /// Why the page failed, as far as iOS tells.
  String? _failureReason(BuildContext context) => switch (_failure) {
    'offline' => localText(
      context,
      'No internet connection.',
      'Tidak ada koneksi internet.',
    ),
    'notFound' => localText(
      context,
      "${_current.host} wasn't found. It may be gone, or blocked by your internet provider.",
      '${_current.host} tidak ditemukan. Mungkin sudah tutup, atau diblokir provider internet Anda.',
    ),
    'noAnswer' => localText(
      context,
      "${_current.host} isn't answering. Try again later.",
      '${_current.host} tidak menjawab. Coba lagi nanti.',
    ),
    'notSecure' => localText(
      context,
      "${_current.host} has no secure connection, or your internet provider blocks it.",
      'Koneksi ke ${_current.host} tidak aman, atau diblokir provider internet Anda.',
    ),
    _ => null,
  };

  void _openInBrowser() =>
      launchUrlExternally(context, _current.toString(), widget.toast);

  /// A new issue for Kuchie about this page, for the reader to finish and send.
  Future<void> _reportIssue() async {
    final page = _current.replace(queryParameters: const {}, fragment: '');
    final address = '$page'.replaceFirst(RegExp(r'[?#]+$'), '');
    final version = ref.read(packageInfoProvider).version;
    final issue = Uri.parse('${KuchieLinks.project}/issues/new').replace(
      queryParameters: {
        'title': 'Website issue: ${page.host}',
        'body': 'Page: $address\nKuchie $version\n\nWhat goes wrong:\n',
      },
    );
    await launchUrlExternally(context, '$issue', widget.toast);
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final padding = MediaQuery.paddingOf(context);
    final dark = theme.brightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        body: Stack(
          children: [
            Positioned.fill(
              child: RouteGlassView(
                child: UiKitView(
                  viewType: _viewType,
                  layoutDirection: Directionality.of(context),
                  creationParams: {
                    ...?_chrome,
                    'url': widget.initial.toString(),
                    'userAgent': ?widget.userAgent,
                  },
                  gestureBlockingPolicy:
                      UiKitViewGestureBlockingPolicy.doNotBlockGesture,
                  creationParamsCodec: const StandardMessageCodec(),
                  onPlatformViewCreated: _onCreated,
                  gestureRecognizers: {
                    Factory<OneSequenceGestureRecognizer>(
                      EagerGestureRecognizer.new,
                    ),
                  },
                ),
              ),
            ),
            if (_failed)
              // Between the native bars, which stay open while a page fails.
              Positioned.fill(
                top: padding.top + 54,
                // The native bottom gap (see BrowserChrome.bottomGap) + 48 + 8.
                bottom:
                    (padding.bottom > 0
                        ? math.max(padding.bottom - 6, 8.0)
                        : 16.0) +
                    56,
                child: Emoticons(
                  illustration: _failure == 'offline'
                      ? KuchieCharacterPhase.offline
                      : KuchieCharacterPhase.fetchFailed,
                  title: l10n.webPageLoadFailed,
                  subTitle: _failureReason(context),
                  button: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 8,
                    children: [
                      FilledButton.tonal(
                        onPressed: () =>
                            unawaited(_channel?.invokeMethod<void>('reload')),
                        child: Text(l10n.retry),
                      ),
                      TextButton(
                        onPressed: _openInBrowser,
                        child: Text(l10n.openInBrowser),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
