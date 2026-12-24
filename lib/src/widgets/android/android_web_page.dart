// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../features/local_collection/presentation/local_ui.dart';
import '../../features/manga_book/presentation/reader/translation/page_translation_service.dart';
import '../../features/manga_book/presentation/reader/translation/page_translation_settings.dart';
import '../../features/manga_book/presentation/reader/translation/page_translation_text.dart';
import '../../global_providers/global_providers.dart';
import '../../utils/extensions/custom_extensions.dart';
import '../../utils/launch_url_in_web.dart';
import '../../utils/misc/toast/toast.dart';
import '../app_bottom_sheet.dart';
import '../emoticons.dart';
import '../in_app_web_view.dart';
import '../kuchie_character_motion.dart';
import '../web_page_help.dart';

part 'android_web_page_menu.dart';

/// A source's or server's page on Android. Its cookies are the app's own, so
/// a sign-in or a passed Cloudflare check reaches the extensions.
class AndroidWebPage extends ConsumerStatefulWidget {
  const AndroidWebPage({
    super.key,
    required this.initial,
    this.serverWebView,
    this.toast,
    this.userAgent,
  });

  final Uri initial;
  final Uri? serverWebView;
  final Toast? toast;

  /// Sent instead of the WebView's own, so cookies a site ties to the user
  /// agent (Cloudflare clearance) also work for extensions.
  final String? userAgent;

  @override
  ConsumerState<AndroidWebPage> createState() => _AndroidWebPageState();
}

class _AndroidWebPageState extends ConsumerState<AndroidWebPage> {
  InAppWebViewController? _web;
  final _find = FindInteractionController();
  final _progress = ValueNotifier<double>(0);
  late final _sites = _WebSitePreferences(ref.read(sharedPreferencesProvider));

  late Uri _url = widget.initial;
  var _loading = true;
  var _canGoBack = false;
  var _canGoForward = false;
  String? _failure;
  _Bar _bar = _Bar.page;

  /// Hosts switched from the menu, until this page closes; the site's
  /// settings decide else.
  final _desktopNow = <String, bool>{};
  var _translating = false;
  var _translated = false;

  bool get _failed => _failure != null;
  bool get _hasUserAgent => widget.userAgent?.isNotEmpty ?? false;
  bool get _secure => _url.scheme == 'https';
  bool _isDesktop(String host) =>
      !_hasUserAgent && (_desktopNow[host] ?? _sites.desktop(host));

  InAppWebViewSettings _settingsFor(String host) => InAppWebViewSettings(
    userAgent: _hasUserAgent ? widget.userAgent : null,
    useShouldOverrideUrlLoading: true,
    javaScriptCanOpenWindowsAutomatically: false,
    preferredContentMode: _isDesktop(host)
        ? UserPreferredContentMode.DESKTOP
        : UserPreferredContentMode.MOBILE,
    textZoom: (_sites.zoom(host) * 100).round(),
    builtInZoomControls: true,
    displayZoomControls: false,
    allowFileAccess: false,
    allowContentAccess: false,
    geolocationEnabled: false,
  );

  Future<void> _refreshHistory() async {
    final web = _web;
    if (web == null) return;
    final (back, forward) = await (web.canGoBack(), web.canGoForward()).wait;
    if (!mounted || back == _canGoBack && forward == _canGoForward) return;
    setState(() {
      _canGoBack = back;
      _canGoForward = forward;
    });
  }

  void _started(WebUri? url) {
    _progress.value = 0;
    setState(() {
      _url = url ?? _url;
      _loading = true;
      _failure = null;
      _translating = false;
      _translated = false;
    });
    unawaited(_web?.setSettings(settings: _settingsFor(_url.host)));
  }

  void _finished() {
    if (!mounted) return;
    setState(() => _loading = false);
    unawaited(_refreshHistory());
  }

  void _failedWith(WebResourceError error) {
    if (error.type == WebResourceErrorType.CANCELLED) return;
    final failure = error.description.contains('INTERNET_DISCONNECTED')
        ? 'offline'
        : _failures[error.type] ?? '';
    setState(() {
      _failure = failure;
      _loading = false;
    });
  }

  Future<NavigationActionPolicy> _decide(NavigationAction action) async {
    final url = action.request.url;
    final scheme = url?.scheme.toLowerCase();
    if (url == null || !action.isForMainFrame) {
      return NavigationActionPolicy.ALLOW;
    }
    if (scheme == 'http' || scheme == 'https') {
      return NavigationActionPolicy.ALLOW;
    }
    // Mail and phone links go to their apps, but only from a tap: a page must
    // not open other apps on its own.
    if (action.hasGesture == true &&
        const {'mailto', 'tel', 'sms', 'geo', 'market'}.contains(scheme)) {
      unawaited(launchUrl(url, mode: LaunchMode.externalApplication));
    }
    return NavigationActionPolicy.CANCEL;
  }

  void _load(Uri url) =>
      unawaited(_web?.loadUrl(urlRequest: URLRequest(url: WebUri.uri(url))));

  void _reload() {
    if (_loading && !_failed) {
      unawaited(_web?.stopLoading());
      _finished();
    } else {
      _load(_url);
    }
  }

  void _back() {
    if (_bar != _Bar.page) {
      _closeBar();
    } else if (_canGoBack) {
      unawaited(_web?.goBack());
    }
  }

  void _closeBar() {
    if (_bar == _Bar.find) unawaited(_find.clearMatches());
    setState(() => _bar = _Bar.page);
  }

  void _setZoom(double zoom) {
    _sites.setZoom(_url.host, zoom);
    setState(() {});
    unawaited(_web?.setSettings(settings: _settingsFor(_url.host)));
  }

  void _setDesktop(bool desktop) {
    _desktopNow[_url.host] = desktop;
    unawaited(
      _web
          ?.setSettings(settings: _settingsFor(_url.host))
          .then((_) => _load(_url)),
    );
  }

  Future<void> _clearData() async {
    final host = _url.host;
    final cookies = CookieManager.instance();
    final url = WebUri.uri(_url);
    await cookies.deleteCookies(url: url);
    // Cookies a site set for all its addresses: ".example.com" too.
    final labels = host.split('.');
    for (var i = 0; i < labels.length - 1; i++) {
      await cookies.deleteCookies(
        url: url,
        domain: '.${labels.skip(i).join('.')}',
      );
    }
    await WebStorageManager.instance().deleteOrigin(origin: _url.origin);
    if (mounted) _load(_url);
  }

  void _openInBrowser() => launchUrlExternally(context, '$_url', widget.toast);

  /// Translates the texts of the page in place, the first ones first.
  Future<void> _translate() async {
    final web = _web;
    if (web == null) return;
    if (_translated) {
      setState(() => _translating = _translated = false);
      await web.callAsyncJavaScript(functionBody: _restoreTexts);
      return;
    }
    final toast = widget.toast ?? Toast(context);
    final failed = context.l10n.errorSomethingWentWrong;
    final target = ref.read(pageTranslationTargetProvider);
    final targetName = translationTargets[target] ?? target;
    final already = localText(
      context,
      'Already in $targetName',
      'Sudah dalam $targetName',
    );
    final device = await ref.read(pageTranslationCapabilitiesProvider.future);
    if (!mounted) return;
    if (!device.translate) {
      _load(
        Uri.https('translate.google.com', '/translate', {
          'sl': 'auto',
          'tl': target,
          'u': '$_url',
        }),
      );
      return;
    }
    setState(() => _translating = true);
    try {
      final page = await web.callAsyncJavaScript(functionBody: _collectTexts);
      final texts = (page?.value as List?)?.cast<String>() ?? const [];
      if (texts.isEmpty) return;
      final sample = texts.join('\n');
      const channel = PageTranslationChannel();
      final language = await channel.languageOf(
        sample.substring(0, math.min(sample.length, 4000)),
      );
      if (language == target) {
        toast.show(already);
        return;
      }
      const batch = 40;
      for (var from = 0; from < texts.length; from += batch) {
        final translated = await channel.translate(
          texts.sublist(from, math.min(from + batch, texts.length)),
          source: language,
          target: target,
        );
        // Another page opened, or the original is wanted back.
        if (!mounted || !_translating) return;
        setState(() => _translated = true);
        await web.callAsyncJavaScript(
          functionBody: _replaceTexts,
          arguments: {'from': from, 'texts': translated},
        );
      }
    } on PlatformException {
      toast.showError(failed);
    } finally {
      if (mounted) setState(() => _translating = false);
    }
  }

  Future<void> _onMenu(_MenuAction action) async {
    switch (action) {
      case _MenuAction.forward:
        await _web?.goForward();
      case _MenuAction.share:
        await SharePlus.instance.share(ShareParams(uri: _url));
      case _MenuAction.openInBrowser:
        _openInBrowser();
      case _MenuAction.reload:
        _reload();
      case _MenuAction.translate:
        await _translate();
      case _MenuAction.pageZoom:
        setState(() => _bar = _Bar.zoom);
      case _MenuAction.findOnPage:
        setState(() => _bar = _Bar.find);
      case _MenuAction.connection:
        await _showConnection();
      case _MenuAction.requestDesktop:
        _setDesktop(!_isDesktop(_url.host));
      case _MenuAction.siteSettings:
        await _showSiteSettings();
      case _MenuAction.reportIssue:
        await reportWebsiteIssue(context, ref, _url, widget.toast);
      case _MenuAction.serverWebView:
        await openInAppWebView(
          context,
          '${widget.serverWebView}',
          toast: widget.toast,
        );
      case _MenuAction.customize:
        await showAppBottomSheet<void>(
          context: context,
          builder: (_) => _CustomizeMenuSheet(sites: _sites),
        );
    }
  }

  Future<void> _showConnection() async {
    final certificate = _secure ? await _web?.getCertificate() : null;
    if (!mounted) return;
    final site = certificate?.issuedTo?.CName;
    final issuer = certificate?.issuedBy?.CName ?? certificate?.issuedBy?.OName;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        icon: Icon(_secure ? Icons.lock_rounded : Icons.lock_open_rounded),
        title: Text(_url.host),
        content: Text(
          [
            _connectionLabel(context, secure: _secure),
            if (site != null && site.isNotEmpty)
              '${localText(context, 'Certificate', 'Sertifikat')}: $site',
            if (issuer != null && issuer.isNotEmpty)
              '${localText(context, 'Issued by', 'Diterbitkan oleh')}: $issuer',
          ].join('\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.l10n.close),
          ),
        ],
      ),
    );
  }

  Future<void> _showSiteSettings() => showAppBottomSheet<void>(
    context: context,
    builder: (_) => _SiteSettingsSheet(
      host: _url.host,
      sites: _sites,
      canRequestDesktop: !_hasUserAgent,
      onDesktop: () {
        _desktopNow.remove(_url.host);
        _setDesktop(_sites.desktop(_url.host));
      },
      onZoom: () => _setZoom(_sites.zoom(_url.host)),
      onClear: _clearData,
    ),
  );

  @override
  void initState() {
    super.initState();
    unawaited(_checkWebView());
  }

  /// A phone without WebView, or with it switched off, never creates the page:
  /// it would load forever. The browser can still open it.
  Future<void> _checkWebView() async {
    try {
      if (await InAppWebViewController.getCurrentWebViewPackage() != null) {
        return;
      }
    } catch (_) {
      return;
    }
    // Some phones do not name theirs; one that works is there by now.
    await Future<void>.delayed(const Duration(seconds: 3));
    if (!mounted || _web != null) return;
    setState(() {
      _failure = '';
      _loading = false;
    });
  }

  @override
  void dispose() {
    // The web view disposes the find controller it was given.
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return PopScope(
      canPop: _bar == _Bar.page && !_canGoBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: _appBar(context),
        body: SafeArea(
          top: false,
          child: Stack(
            children: [
              Positioned.fill(
                child: InAppWebView(
                  initialUrlRequest: URLRequest(
                    url: WebUri.uri(widget.initial),
                  ),
                  initialSettings: _settingsFor(widget.initial.host),
                  findInteractionController: _find,
                  onWebViewCreated: (web) => _web = web,
                  onLoadStart: (_, url) => _started(url),
                  onLoadStop: (_, _) => _finished(),
                  onProgressChanged: (_, progress) {
                    _progress.value = progress / 100;
                  },
                  onUpdateVisitedHistory: (_, url, _) {
                    if (url != null && !_failed) setState(() => _url = url);
                    unawaited(_refreshHistory());
                  },
                  onReceivedError: (_, request, error) {
                    if (request.isForMainFrame ?? true) _failedWith(error);
                  },
                  // An address with a bad certificate stays closed.
                  onReceivedServerTrustAuthRequest: (_, challenge) async {
                    if (mounted &&
                        challenge.protectionSpace.host == _url.host) {
                      setState(() {
                        _failure = 'notSecure';
                        _loading = false;
                      });
                    }
                    return ServerTrustAuthResponse(
                      action: ServerTrustAuthResponseAction.CANCEL,
                    );
                  },
                  shouldOverrideUrlLoading: (_, action) => _decide(action),
                  onRenderProcessGone: (_, _) => setState(() {
                    _failure = '';
                    _loading = false;
                  }),
                ),
              ),
              if (_failed)
                Positioned.fill(
                  child: ColoredBox(
                    color: context.theme.scaffoldBackgroundColor,
                    child: Emoticons(
                      illustration: _failure == 'offline'
                          ? KuchieCharacterPhase.offline
                          : KuchieCharacterPhase.fetchFailed,
                      title: l10n.webPageLoadFailed,
                      subTitle: webPageFailureReason(
                        context,
                        _url.host,
                        _failure,
                      ),
                      button: Column(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 8,
                        children: [
                          FilledButton.tonal(
                            onPressed: _reload,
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
                ),
            ],
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _appBar(BuildContext context) {
    final l10n = context.l10n;
    final progress = PreferredSize(
      preferredSize: const Size.fromHeight(4),
      child: SizedBox(
        height: 4,
        child: _loading && !_failed
            ? ValueListenableBuilder(
                valueListenable: _progress,
                builder: (_, value, _) =>
                    LinearProgressIndicator(value: value < .08 ? null : value),
              )
            : null,
      ),
    );
    final close = IconButton(
      tooltip: l10n.close,
      icon: const Icon(Icons.close_rounded),
      onPressed: _bar == _Bar.page ? () => Navigator.pop(context) : _closeBar,
    );
    return switch (_bar) {
      _Bar.find => AppBar(
        leading: close,
        titleSpacing: 0,
        bottom: progress,
        title: TextField(
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: l10n.webViewFindOnPage,
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
          ),
          onChanged: (text) =>
              text.isEmpty ? _find.clearMatches() : _find.findAll(find: text),
          onSubmitted: (_) => _find.findNext(),
        ),
        actions: [
          IconButton(
            tooltip: MaterialLocalizations.of(context).previousPageTooltip,
            icon: const Icon(Icons.keyboard_arrow_up_rounded),
            onPressed: () => _find.findNext(forward: false),
          ),
          IconButton(
            tooltip: MaterialLocalizations.of(context).nextPageTooltip,
            icon: const Icon(Icons.keyboard_arrow_down_rounded),
            onPressed: _find.findNext,
          ),
        ],
      ),
      _Bar.zoom => AppBar(
        leading: close,
        titleSpacing: 0,
        bottom: progress,
        title: Text(l10n.webViewPageZoom),
        actions: [_ZoomSteps(zoom: _sites.zoom(_url.host), onZoom: _setZoom)],
      ),
      _Bar.page => AppBar(
        leading: close,
        titleSpacing: 0,
        bottom: progress,
        title: Row(
          spacing: 6,
          children: [
            Icon(
              _secure ? Icons.lock_rounded : Icons.lock_open_rounded,
              size: 16,
              semanticLabel: _connectionLabel(context, secure: _secure),
            ),
            Flexible(
              child: Text(
                _url.hasPort ? '${_url.host}:${_url.port}' : _url.host,
                style: context.textTheme.titleMedium,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: _loading && !_failed ? l10n.webViewStop : l10n.reload,
            icon: Icon(
              _loading && !_failed
                  ? Icons.close_rounded
                  : Icons.refresh_rounded,
            ),
            onPressed: _reload,
          ),
          _PageMenu(
            sites: _sites,
            canGoForward: _canGoForward,
            enabled: !_failed,
            desktop: _isDesktop(_url.host),
            canRequestDesktop: !_hasUserAgent,
            translated: _translated,
            translating: _translating,
            secure: _secure,
            hasServerWebView: widget.serverWebView != null,
            onSelected: _onMenu,
          ),
        ],
      ),
    };
  }
}

enum _Bar { page, find, zoom }

final _failures = {
  WebResourceErrorType.HOST_LOOKUP: 'notFound',
  WebResourceErrorType.TIMEOUT: 'noAnswer',
  WebResourceErrorType.CANNOT_CONNECT_TO_HOST: 'noAnswer',
  WebResourceErrorType.FAILED_SSL_HANDSHAKE: 'notSecure',
};

String _connectionLabel(BuildContext context, {required bool secure}) => secure
    ? localText(context, 'Secure Connection', 'Koneksi Aman')
    : localText(context, 'Not Secure', 'Tidak Aman');

/// The texts the page shows, kept beside their places for [_replaceTexts].
/// The same as in ios/Runner/InAppWebView.swift.
const _collectTexts = r'''
const skip = 'script,style,noscript,textarea,code,pre,[translate=no],.notranslate';
const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
const nodes = [];
while (nodes.length < 1500 && walker.nextNode()) {
  const node = walker.currentNode, parent = node.parentElement;
  if (!parent || !/\p{L}{2}/u.test(node.data) || parent.closest(skip)) continue;
  if (!parent.getClientRects().length) continue;
  nodes.push(node);
}
window.kuchieTexts = nodes.map((node) => ({ node, text: node.data }));
return nodes.map((node) => node.data.trim());
''';

const _replaceTexts = r'''
texts.forEach((text, index) => {
  const entry = (window.kuchieTexts || [])[from + index];
  if (!entry || entry.node.data !== entry.text) return;
  entry.node.data = entry.text.match(/^\s*/)[0] + text + entry.text.match(/\s*$/)[0];
  entry.shown = entry.node.data;
});
''';

const _restoreTexts = r'''
for (const entry of window.kuchieTexts || []) {
  if (entry.shown !== undefined && entry.node.data === entry.shown) entry.node.data = entry.text;
}
window.kuchieTexts = undefined;
''';
