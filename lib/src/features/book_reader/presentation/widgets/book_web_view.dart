// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../utils/platform/platform_runtime.dart';
import '../../data/book_server.dart';

/// The page that shows a book, for calling into it.
abstract interface class BookPage {
  void call(String method, [List<Object?> arguments]);
}

/// What the page says: see assets/book/kuchie.js, and 'gone' once the system
/// has closed it.
typedef BookMessage = void Function(BookPage page, String type, Object? data);

typedef BookViewBuilder =
    Widget Function({
      required Key key,
      required BookServer server,
      required BookMessage onMessage,
    });

/// Replaced in tests, where there is no web view.
final bookViewBuilderProvider = Provider<BookViewBuilder>(
  (ref) =>
      ({required key, required server, required onMessage}) =>
          BookWebView(key: key, server: server, onMessage: onMessage),
);

/// Shows a book in a web view of its own, which gets everything from
/// [server] and has no way out to the network.
class BookWebView extends StatefulWidget {
  const BookWebView({super.key, required this.server, required this.onMessage});

  final BookServer server;
  final BookMessage onMessage;

  @override
  State<BookWebView> createState() => _BookWebViewState();
}

class _BookWebViewState extends State<BookWebView> implements BookPage {
  static const _scheme = 'kuchie-book';
  static const _host = 'book.invalid';

  /// Android gives pages of an own scheme no origin, which modules need; its
  /// requests for the reserved host never leave the app.
  static final _home = isAndroidRuntime
      ? 'https://$_host/index.html'
      : '$_scheme://$_host/index.html';

  InAppWebViewController? _web;

  @override
  void call(String method, [List<Object?> arguments = const []]) {
    final web = _web;
    if (web == null || !mounted) return;
    final values = arguments.map(jsonEncode).join(',');
    web
        .evaluateJavascript(source: 'void kuchie.$method($values)')
        .catchError((Object error) => debugPrint('$error'))
        .ignore();
  }

  void _tell(String type, [Object? data]) {
    if (mounted) widget.onMessage(this, type, data);
  }

  void _created(InAppWebViewController web) {
    _web = web;
    web
      ..addJavaScriptHandler(
        handlerName: 'book',
        callback: (List<dynamic> arguments) {
          if (arguments case [final String type, ...final rest]) {
            _tell(type, rest.firstOrNull);
          }
        },
      )
      // For books whose fonts are scrambled with their own number.
      ..addJavaScriptHandler(
        handlerName: 'sha1',
        callback: (List<dynamic> arguments) =>
            sha1.convert(utf8.encode('${arguments.firstOrNull}')).toString(),
      );
  }

  Future<CustomSchemeResponse> _load(WebResourceRequest request) async {
    // Without an answer the page would wait for ever.
    final answer = await widget.server.answer(request.url);
    return CustomSchemeResponse(data: answer.bytes, contentType: answer.type);
  }

  Future<WebResourceResponse?> _intercept(WebResourceRequest request) async {
    if (request.url.scheme == 'blob' || request.url.scheme == 'data') {
      return null;
    }
    if (request.url.host != _host) {
      return WebResourceResponse(
        statusCode: 403,
        reasonPhrase: 'Blocked',
        data: Uint8List(0),
      );
    }
    final answer = await widget.server.answer(request.url);
    return WebResourceResponse(
      contentType: answer.type,
      contentEncoding: answer.type.startsWith('text/') ? 'utf-8' : null,
      statusCode: 200,
      reasonPhrase: 'OK',
      data: answer.bytes,
    );
  }

  /// The page stays, and only chapters open inside it.
  NavigationActionPolicy _decide(NavigationAction action) {
    final url = action.request.url;
    final inside = action.isForMainFrame
        ? url?.toString() == _home
        : url?.scheme == 'blob' || url?.scheme == 'about';
    return inside
        ? NavigationActionPolicy.ALLOW
        : NavigationActionPolicy.CANCEL;
  }

  @override
  Widget build(BuildContext context) => InAppWebView(
    initialUrlRequest: URLRequest(url: WebUri(_home)),
    initialUserScripts: UnmodifiableListView(const []),
    initialSettings: InAppWebViewSettings(
      resourceCustomSchemes: isAndroidRuntime ? const [] : const [_scheme],
      useShouldInterceptRequest: isAndroidRuntime,
      useShouldOverrideUrlLoading: true,
      contentBlockers: isAndroidRuntime
          ? const []
          : [
              // WebKit knows no "or" here, and shows nothing if a rule is bad.
              for (final address in const ['^https?:', '^wss?:'])
                ContentBlocker(
                  trigger: ContentBlockerTrigger(urlFilter: address),
                  action: ContentBlockerAction(
                    type: ContentBlockerActionType.BLOCK,
                  ),
                ),
            ],
      javaScriptBridgeForMainFrameOnly: true,
      javaScriptHandlersForMainFrameOnly: true,
      pluginScriptsForMainFrameOnly: true,
      javaScriptCanOpenWindowsAutomatically: false,
      supportMultipleWindows: false,
      // Books leave nothing behind outside the catalog.
      incognito: true,
      cacheEnabled: false,
      databaseEnabled: false,
      domStorageEnabled: false,
      geolocationEnabled: false,
      allowFileAccess: false,
      allowContentAccess: false,
      safeBrowsingEnabled: false,
      transparentBackground: true,
      disallowOverScroll: true,
      overScrollMode: OverScrollMode.NEVER,
      verticalScrollBarEnabled: false,
      horizontalScrollBarEnabled: false,
      contentInsetAdjustmentBehavior:
          ScrollViewContentInsetAdjustmentBehavior.NEVER,
      allowsLinkPreview: false,
      displayZoomControls: false,
      // The text has its own size setting.
      textZoom: 100,
      minimumFontSize: 1,
      isInspectable: kDebugMode,
    ),
    gestureRecognizers: {
      Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
    },
    onWebViewCreated: _created,
    onLoadResourceWithCustomScheme: isAndroidRuntime
        ? null
        : (_, request) => _load(request),
    shouldInterceptRequest: isAndroidRuntime
        ? (_, request) => _intercept(request)
        : null,
    shouldOverrideUrlLoading: (_, action) async => _decide(action),
    onConsoleMessage: kDebugMode
        ? (_, message) => debugPrint('book: ${message.message}')
        : null,
    // Short of memory, the system closes the page of a book.
    onWebContentProcessDidTerminate: (_) => _tell('gone'),
    onRenderProcessGone: (_, _) => _tell('gone'),
  );
}
