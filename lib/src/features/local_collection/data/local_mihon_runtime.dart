import 'dart:async';
import 'dart:convert';
import 'dart:io' show InternetAddress;
import 'dart:isolate';
import 'dart:typed_data' show BytesBuilder, Uint8List;

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:pointycastle/digests/sha256.dart';

class MihonRuntimeSource {
  const MihonRuntimeSource({
    required this.id,
    required this.name,
    required this.language,
    this.homepage,
    this.supportsLatest = true,
    this.preferences = const [],
  });

  final String id;
  final String name;
  final String language;
  final Uri? homepage;
  final bool supportsLatest;

  /// The source's saved settings, sent with every request so a freshly
  /// started runtime reads the values the reader chose (Mihon's
  /// ConfigurableSource preferences).
  final List<MihonPreference> preferences;

  MihonRuntimeSource withPreferences(List<MihonPreference> preferences) =>
      MihonRuntimeSource(
        id: id,
        name: name,
        language: language,
        homepage: homepage,
        supportsLatest: supportsLatest,
        preferences: preferences,
      );
}

enum MihonPreferenceKind {
  checkBox('checkBoxPreference'),
  toggle('switchPreferenceCompat'),
  text('editTextPreference'),
  list('listPreference'),
  multiSelect('multiSelectListPreference');

  const MihonPreferenceKind(this.wireName);
  final String wireName;
}

/// One setting from an extension's preference screen.
///
/// The runtime describes each setting as `{key, <kind>: {...}}`; Kuchie keeps
/// that shape so a changed value goes back exactly as the runtime expects.
class MihonPreference {
  const MihonPreference._(this.key, this.kind, this._fields);

  /// Parses one runtime entry, or returns null for kinds Kuchie cannot show.
  static MihonPreference? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final key = raw['key'];
    if (key is! String || key.isEmpty || key.length > 256) return null;
    for (final kind in MihonPreferenceKind.values) {
      final fields = raw[kind.wireName];
      if (fields is Map) {
        return MihonPreference._(key, kind, Map<String, Object?>.from(fields));
      }
    }
    return null;
  }

  final String key;
  final MihonPreferenceKind kind;
  final Map<String, Object?> _fields;

  String get title => _label(_fields['title']) ?? key;
  String get summary => _label(_fields['summary']) ?? '';
  String? get dialogTitle => _label(_fields['dialogTitle']);
  String? get dialogMessage => _label(_fields['dialogMessage']);

  bool get checked => _fields['value'] == true;
  String get text => switch (_fields['value'] ?? _fields['text']) {
    final String value => value,
    _ => '',
  };
  List<String> get entries => _strings(_fields['entries']);
  List<String> get entryValues => _strings(_fields['entryValues']);

  /// The chosen entry of a list setting, or -1 when none is chosen.
  int get selectedIndex => switch (_fields['valueIndex']) {
    final int index when index >= 0 && index < entryValues.length => index,
    _ => -1,
  };
  Set<String> get selectedValues => _strings(_fields['values']).toSet();

  MihonPreference withChecked(bool value) => _with({'value': value});
  MihonPreference withText(String value) =>
      _with({'value': value, 'text': value});
  MihonPreference withSelectedIndex(int index) => _with({'valueIndex': index});
  MihonPreference withSelectedValues(Set<String> values) => _with({
    'values': [
      for (final value in entryValues)
        if (values.contains(value)) value,
    ],
  });

  MihonPreference _with(Map<String, Object?> changes) =>
      MihonPreference._(key, kind, {..._fields, ...changes});

  Map<String, Object?> toJson() => {'key': key, kind.wireName: _fields};

  static String? _label(Object? value) =>
      value is String && value.trim().isNotEmpty ? value : null;

  static List<String> _strings(Object? value) =>
      value is List ? [for (final item in value) '$item'] : const [];
}

class MihonRuntimeManga {
  const MihonRuntimeManga({
    required this.locator,
    required this.title,
    this.description = '',
    this.cover,
    this.coverHeaders = const {},
    this.author = '',
    this.artist = '',
    this.status = 0,
    this.genres = const [],
  });

  final String locator;
  final String title;
  final String description;
  final Uri? cover;
  final Map<String, String> coverHeaders;
  final String author;
  final String artist;
  final int status;
  final List<String> genres;

  String get stableLocator => _stableLocator(locator);
}

class MihonRuntimeChapter {
  const MihonRuntimeChapter({
    required this.locator,
    required this.title,
    this.uploadDate,
    this.number,
  });

  final String locator;
  final String title;
  final DateTime? uploadDate;
  final double? number;

  String get stableLocator => _stableLocator(locator);
}

String _stableLocator(String locator) {
  final chapter = _splitChapterLocator(locator).url;
  const marker = '|mangayomi-memo|';
  final index = chapter.lastIndexOf(marker);
  return index > 0 ? chapter.substring(0, index) : chapter;
}

/// Kuchie keeps a runtime chapter as one string: the extension's URL, then
/// the rest of the SChapter Mihon hands back to `getPageList` (name,
/// scanlator, number, date). Sources such as Guya pick a translation group by
/// scanlator, so pages need it. IDs come from the URL alone.
const _chapterMarker = '|kuchie-chapter|';

String _chapterLocator(String url, Map<String, Object?> chapter) {
  final fields = {
    for (final key in const [
      'name',
      'scanlator',
      'chapter_number',
      'date_upload',
    ])
      if (chapter[key] case final value?
          when value is num || (value is String && value.isNotEmpty))
        key: value is String && value.length > 1024
            ? value.substring(0, 1024)
            : value,
  };
  if (fields.isEmpty) return url;
  return '$url$_chapterMarker${base64Url.encode(utf8.encode(jsonEncode(fields)))}';
}

({String url, Map<String, Object?> fields}) _splitChapterLocator(
  String locator,
) {
  final index = locator.lastIndexOf(_chapterMarker);
  if (index < 0) return (url: locator, fields: const {});
  try {
    final decoded = jsonDecode(
      utf8.decode(
        base64Url.decode(locator.substring(index + _chapterMarker.length)),
      ),
    );
    return (
      url: locator.substring(0, index),
      fields: decoded is Map<String, Object?> ? decoded : const {},
    );
  } on FormatException {
    return (url: locator.substring(0, index), fields: const {});
  }
}

class MihonRuntimePage {
  const MihonRuntimePage({required this.url, this.headers = const {}});

  final Uri url;
  final Map<String, String> headers;
}

class MihonRuntimeException implements Exception {
  const MihonRuntimeException(this.message, {this.statusCode, this.detail});

  final String message;
  final int? statusCode;

  /// What the extension itself reported (`HTTP error 404`, a site's
  /// Cloudflare block...), shortened for display. Null when it said nothing.
  final String? detail;

  /// The site refused the request in a way a browser check or another user
  /// agent can fix.
  bool get looksBlocked {
    final text = detail?.toLowerCase() ?? '';
    return text.contains('cloudflare') ||
        text.contains('error code: 10') ||
        text.contains('http error 403') ||
        text.contains('http error 503') ||
        text.contains('http 403') ||
        text.contains('http 503');
  }

  @override
  String toString() => message;
}

class MihonRuntimeUnavailable extends MihonRuntimeException {
  const MihonRuntimeUnavailable(super.message, {this.missing = false});

  /// True when this build has no runtime at all, as opposed to a runtime that
  /// failed to start or answer this time.
  final bool missing;
}

/// Talks to the M-Extension-Server HTTP bridge inside this app.
class MihonRuntimeClient {
  MihonRuntimeClient({
    http.Client? client,
    Future<Uri> Function()? resolveEndpoint,
    Future<Map<String, String>> Function()? webViewHeaders,
    Future<String?> Function(Uri site)? siteCookies,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       _webViewHeaders = webViewHeaders,
       _siteCookies = siteCookies,
       _resolveEndpoint = resolveEndpoint == null
           ? _startEmbeddedServer
           : (() async => (url: await resolveEndpoint(), token: null));

  static const _channel = MethodChannel('m_extension_server');
  static const _preferredPort = 34879;
  // Long enough for the runtime's 30-second Cloudflare solve plus the request
  // itself; loading a large APK (dex to JVM translation) gets longer still.
  static const _timeout = Duration(seconds: 90);
  static const _loadTimeout = Duration(minutes: 3);
  // A cold start boots the interpreter and the whole runtime; older iPhones
  // need well over a minute for it.
  static const _startTimeout = Duration(minutes: 3);
  static const _readerFirst = Duration(seconds: 20);
  static const _maxResponseBytes = 12 * 1024 * 1024;
  static const _maxApkBytes = 16 * 1024 * 1024;

  /// What an open series page or chapter waits for. The runtime answers these
  /// beside a chapter check or Browse, which can take half a minute.
  static const _readingMethods = {
    'getDetailsManga',
    'getMangaUrl',
    'getChapterUrl',
    'getPageList',
  };
  static final _sourceId = RegExp(r'^-?\d{1,19}$');
  static final _portSuffix = RegExp(r'\bport (\d+)$');
  static final _headerName = RegExp(r'^[A-Za-z0-9!#$%&\x27*+.^_`|~\-]+$');
  static const _unsafeImageHeaders = {
    'connection',
    'content-length',
    'host',
    'keep-alive',
    'proxy-authorization',
    'proxy-connection',
    'te',
    'trailer',
    'transfer-encoding',
    'upgrade',
    'x-kuchie-runtime-token',
  };

  final http.Client _client;
  final bool _ownsClient;

  /// Offers this device's WebViews to extensions (see RemoteWebViewServer).
  final Future<Map<String, String>> Function()? _webViewHeaders;

  /// The WebView's cookies for a source's site, as a `Cookie` header value.
  /// The runtime adds them to its own jar, so a check the reader passed in
  /// Kuchie's browser also lets the extension through.
  final Future<String?> Function(Uri site)? _siteCookies;
  final Future<_RuntimeAddress> Function() _resolveEndpoint;
  final _keys = Expando<String>();
  Future<_RuntimeEndpoint>? _endpoint;

  void close() {
    if (_ownsClient) _client.close();
  }

  /// Starts the runtime ahead of the first request, so opening an extension
  /// does not wait for the interpreter to boot. Failures surface later, on
  /// the request that needs the runtime.
  Future<void> warmUp() async {
    try {
      await _readyEndpoint();
    } on Exception {
      // Reported by the next real request.
    }
  }

  /// Empties the cookie jar extensions share, including Cloudflare
  /// clearance. A runtime that has not started holds no cookies.
  Future<void> clearCookies() async {
    final flight = _endpoint;
    if (flight == null) return;
    final endpoint = await flight;
    await _send(
      endpoint.url.replace(path: '/cookies'),
      token: endpoint.token,
      method: 'DELETE',
    );
  }

  /// Loads [apk] into the runtime so its first request skips the APK upload
  /// and translation.
  Future<void> preload(Uint8List apk) async {
    try {
      await _invoke(apk, 'extensionInfo');
    } on Exception {
      // Reported by the next real request.
    }
  }

  /// A sync's installs ([background]) let what the reader opened go first:
  /// converting one takes seconds, and the runtime does few at a time.
  Future<List<MihonRuntimeSource>> inspect(
    Uint8List apk, {
    required String packageName,
    bool background = false,
  }) async {
    final response = background
        ? await _behindTheReader(() => _invoke(apk, 'extensionInfo'))
        : await _invoke(apk, 'extensionInfo');
    final extension = _object(response.result);
    if (extension['packageName'] != packageName ||
        extension['itemType'] != 'manga') {
      throw const MihonRuntimeException(
        'The APK does not match the manga extension in the repository.',
      );
    }
    final entries = _list(extension['sources'], limit: 1000);
    if (entries.isEmpty) {
      throw const MihonRuntimeException(
        'The extension has no compatible manga sources.',
      );
    }
    return [for (final entry in entries) _parseSource(_object(entry))];
  }

  /// The source's search filters as the extension reports them: each entry
  /// has a `name`, a `state` and, for selections and sorts, `values`.
  Future<List<Map<String, Object?>>> filters(
    Uint8List apk,
    MihonRuntimeSource source,
  ) async {
    final response = await _invoke(apk, 'filtersManga', source: source);
    final result = response.result;
    final entries = result is Map ? result['filterList'] ?? result : result;
    return [
      for (final entry in _list(entries, limit: 500))
        if (entry is Map) {for (final e in entry.entries) '${e.key}': e.value},
    ];
  }

  /// [filterList] is the runtime's JFilterList shape, matched by filter name;
  /// with filters, a source is searched even when [query] is empty.
  Future<({List<MihonRuntimeManga> items, bool hasMore})> browse(
    Uint8List apk,
    MihonRuntimeSource source, {
    required String query,
    required bool latest,
    required int page,
    List<Map<String, Object?>> filterList = const [],
  }) async {
    final search = query.isNotEmpty || filterList.isNotEmpty;
    final response = await _invoke(
      apk,
      search
          ? 'getSearchManga'
          : latest && source.supportsLatest
          ? 'getLatestManga'
          : 'getPopularManga',
      source: source,
      arguments: {
        'page': page,
        if (search) 'search': query,
        if (filterList.isNotEmpty) 'filterList': filterList,
      },
    );
    final data = _object(response.result);
    final mangas = _list(data['mangas'], limit: 20000);
    return (
      items: [
        for (final manga in mangas)
          _parseManga(_object(manga), response.endpoint),
      ],
      hasMore: data['hasNextPage'] == true,
    );
  }

  Future<MihonRuntimeManga> details(
    Uint8List apk,
    MihonRuntimeSource source,
    MihonRuntimeManga manga,
  ) async {
    final response = await _oneAtATime(
      source,
      manga,
      () => _invoke(
        apk,
        'getDetailsManga',
        source: source,
        arguments: {'mangaData': _mangaPayload(manga)},
      ),
    );
    // Like Mihon, details refine the entry the reader opened: an extension
    // that leaves the URL or title empty keeps the ones from the listing.
    return _parseManga(
      _object(response.result),
      response.endpoint,
      listed: manga,
    );
  }

  /// The page of [manga] on the source's own site, as the extension builds it;
  /// null for a source without one.
  Future<Uri?> mangaPage(
    Uint8List apk,
    MihonRuntimeSource source,
    MihonRuntimeManga manga,
  ) async {
    final response = await _invoke(
      apk,
      'getMangaUrl',
      source: source,
      arguments: {'mangaData': _mangaPayload(manga)},
    );
    return _webPage(response.result);
  }

  /// The page of [chapter] on the source's own site, as the extension builds
  /// it; null for a source without one.
  Future<Uri?> chapterPage(
    Uint8List apk,
    MihonRuntimeSource source,
    MihonRuntimeChapter chapter,
  ) async {
    final locator = _splitChapterLocator(chapter.locator);
    final response = await _invoke(
      apk,
      'getChapterUrl',
      source: source,
      arguments: {
        'chapterData': {
          'name': chapter.title,
          ...locator.fields,
          'url': locator.url,
        },
      },
    );
    return _webPage(response.result);
  }

  static Uri? _webPage(Object? result) {
    final page = Uri.tryParse(switch (result) {
      final String address => address.trim(),
      _ => '',
    });
    return page != null &&
            (page.scheme == 'https' || page.scheme == 'http') &&
            page.host.isNotEmpty
        ? page
        : null;
  }

  /// The source's settings with their current values; empty when the source
  /// has none.
  Future<List<MihonPreference>> preferences(
    Uint8List apk,
    MihonRuntimeSource source,
  ) async {
    final response = await _invoke(apk, 'preferencesManga', source: source);
    return _preferences(response.result);
  }

  /// Applies one changed setting and returns every setting afterwards, since
  /// a change can update other settings' values or summaries.
  Future<List<MihonPreference>> setPreference(
    Uint8List apk,
    MihonRuntimeSource source,
    MihonPreference changed,
  ) async {
    final response = await _invoke(
      apk,
      'setPreferenceManga',
      source: source,
      arguments: {
        'preferences': [
          for (final item in source.preferences)
            if (item.key != changed.key) item.toJson(),
          changed.toJson(),
          {'key': _bridgeContextKey, 'changedPreferenceKey': changed.key},
        ],
      },
    );
    return _preferences(response.result);
  }

  static const _bridgeContextKey = '__mangayomi_bridge_context__';

  static List<MihonPreference> _preferences(Object? result) => [
    for (final entry in _list(result, limit: 512))
      ?MihonPreference.tryParse(entry),
  ];

  /// The last details or chapters request for each manga still running.
  static final _mangaRequests = <String, Future<void>>{};

  /// Extensions may refuse the details and chapters of one manga at once
  /// ("getMangaUpdate must not be called concurrently for same manga"), so
  /// [request] waits for the one before it.
  static Future<T> _oneAtATime<T>(
    MihonRuntimeSource source,
    MihonRuntimeManga manga,
    Future<T> Function() request,
  ) async {
    final key = '${source.id}/${manga.stableLocator}';
    final before = _mangaRequests[key];
    final done = Completer<void>();
    _mangaRequests[key] = done.future;
    try {
      await before;
      return await request();
    } finally {
      if (_mangaRequests[key] == done.future) {
        unawaited(_mangaRequests.remove(key));
      }
      done.complete();
    }
  }

  Future<List<MihonRuntimeChapter>> chapters(
    Uint8List apk,
    MihonRuntimeSource source,
    MihonRuntimeManga manga,
  ) async {
    final response = await _oneAtATime(
      source,
      manga,
      () => _invoke(
        apk,
        'getChapterList',
        source: source,
        arguments: {'mangaData': _mangaPayload(manga)},
      ),
    );
    return [
      for (final value in _list(response.result, limit: 10000))
        _parseChapter(_object(value)),
    ];
  }

  Future<List<MihonRuntimePage>> pages(
    Uint8List apk,
    MihonRuntimeSource source,
    MihonRuntimeChapter chapter,
  ) async {
    final response = await _invoke(
      apk,
      'getPageList',
      source: source,
      arguments: {
        'chapterData': {
          'name': chapter.title,
          ..._splitChapterLocator(chapter.locator).fields,
          'url': _splitChapterLocator(chapter.locator).url,
        },
      },
    );
    final entries = _list(response.result, limit: 20000);
    if (entries.isEmpty) {
      throw const MihonRuntimeException('The extension returned no pages.');
    }
    // Pages are downloaded by Kuchie, not the runtime. Without the user
    // agent the extension's own requests use, image servers that check it
    // (Danbooru's CDN) refuse the generic one iOS would send.
    final userAgent = (await _webViewHeaders?.call())?['User-Agent'];
    return [
      for (final entry in entries)
        _withUserAgent(
          _parsePage(_object(entry), response.endpoint),
          userAgent,
        ),
    ];
  }

  static MihonRuntimePage _withUserAgent(
    MihonRuntimePage page,
    String? userAgent,
  ) {
    if (userAgent == null ||
        page.headers.keys.any((key) => key.toLowerCase() == 'user-agent')) {
      return page;
    }
    return MihonRuntimePage(
      url: page.url,
      headers: Map.unmodifiable({...page.headers, 'User-Agent': userAgent}),
    );
  }

  Future<_RuntimeEndpoint> _readyEndpoint() async {
    final flight = _endpoint ??= _connect();
    try {
      return await flight;
    } catch (_) {
      if (identical(_endpoint, flight)) _endpoint = null;
      rethrow;
    }
  }

  Future<_RuntimeEndpoint> _connect() async {
    try {
      try {
        return await _checkRuntime();
      } on http.ClientException {
        // iOS closes a suspended app's listener. Asking again makes the
        // runtime notice and open a new one.
        return await _checkRuntime();
      }
    } on http.ClientException {
      throw const MihonRuntimeUnavailable(
        'Could not reach the extension runtime.',
      );
    } on TimeoutException {
      throw const MihonRuntimeUnavailable(
        'The extension runtime took too long to start.',
      );
    }
  }

  Future<_RuntimeEndpoint> _checkRuntime() async {
    final endpoint = await _resolveEndpoint().timeout(_startTimeout);
    final url = endpoint.url;
    if (url.scheme != 'http' ||
        url.host != '127.0.0.1' ||
        !url.hasPort ||
        url.port < 1 ||
        url.userInfo.isNotEmpty ||
        (url.path.isNotEmpty && url.path != '/') ||
        url.hasQuery ||
        url.hasFragment) {
      throw const MihonRuntimeUnavailable('Invalid extension runtime address.');
    }
    final capabilities = _object(
      await _send(url.replace(path: '/capabilities'), token: endpoint.token),
    );
    if (capabilities['extensionInfo'] != true ||
        capabilities['extensionHandles'] != true) {
      throw const MihonRuntimeUnavailable(
        'This extension runtime version is incompatible.',
      );
    }
    return (
      url: endpoint.url,
      token: endpoint.token,
      takesUploads: capabilities['extensionUpload'] == true,
    );
  }

  static Future<_RuntimeAddress> _startEmbeddedServer() async {
    try {
      final response = await _channel.invokeMethod<Object?>('startServer', {
        'port': _preferredPort,
      });
      final port = switch (response) {
        {'port': final int port} => port,
        final String status =>
          int.tryParse(status) ??
              int.tryParse(_portSuffix.firstMatch(status)?.group(1) ?? ''),
        _ => null,
      };
      if (port == null || port < 1 || port > 65535) {
        throw const MihonRuntimeUnavailable(
          'The extension runtime did not start.',
        );
      }
      final token = response is Map ? response['token'] : null;
      if (token != null &&
          (token is! String ||
              token.isEmpty ||
              token.length > 256 ||
              token.contains(RegExp(r'\s')))) {
        throw const MihonRuntimeUnavailable(
          'Invalid extension runtime credentials.',
        );
      }
      return (
        url: Uri(scheme: 'http', host: '127.0.0.1', port: port),
        token: token as String?,
      );
    } on MissingPluginException {
      throw const MihonRuntimeUnavailable(
        'The extension runtime is unavailable on this device.',
        missing: true,
      );
    } on PlatformException catch (error) {
      final message = error.message ?? 'The extension runtime did not start.';
      throw MihonRuntimeUnavailable(
        message,
        // The native bridge reports a build without the embedded runtime.
        missing: message.contains('unavailable on this build'),
      );
    }
  }

  /// Sources being read now, and who waits until none is.
  int _reading = 0;
  Completer<void>? _readingDone;
  Future<void> _lastInBackground = Future.value();

  /// Runs [install] once the installs asked for before it are done and the
  /// reader isn't waiting for a source, or [_readerFirst] later.
  Future<T> _behindTheReader<T>(Future<T> Function() install) {
    final turn = _lastInBackground.then((_) async {
      if (_reading > 0) {
        await (_readingDone ??= Completer()).future.timeout(
          _readerFirst,
          onTimeout: () {},
        );
      }
      return install();
    });
    _lastInBackground = turn.then<void>((_) {}, onError: (Object _) {});
    return turn;
  }

  Future<({Uri endpoint, Object? result})> _invoke(
    Uint8List apk,
    String method, {
    MihonRuntimeSource? source,
    Map<String, Object?> arguments = const {},
  }) async {
    if (source == null) return _call(apk, method, arguments: arguments);
    _reading++;
    try {
      return await _call(apk, method, source: source, arguments: arguments);
    } finally {
      if (--_reading == 0) {
        _readingDone?.complete();
        _readingDone = null;
      }
    }
  }

  Future<({Uri endpoint, Object? result})> _call(
    Uint8List apk,
    String method, {
    MihonRuntimeSource? source,
    Map<String, Object?> arguments = const {},
  }) async {
    if (apk.isEmpty || apk.length > _maxApkBytes) {
      throw const MihonRuntimeException(
        'The extension APK has an invalid size.',
      );
    }
    final key = _keys[apk] ??= SHA256Digest()
        .process(apk)
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    final body = {
      'method': method,
      if (source != null) 'sourceId': source.id,
      if (source != null && source.preferences.isNotEmpty)
        'preferences': [for (final item in source.preferences) item.toJson()],
      ...arguments,
    };

    Future<({Uri endpoint, Object? result})> execute(
      _RuntimeEndpoint endpoint,
    ) async {
      final target = endpoint.url.replace(path: '/dalvik');
      final site = source?.homepage;
      final cookies = site == null ? null : await _siteCookies?.call(site);
      final extraHeaders = {
        ...await _webViewHeaders?.call() ?? const {},
        if (_readingMethods.contains(method)) 'Kuchie-Lane': 'reading',
        if (site != null && cookies != null && cookies.isNotEmpty) ...{
          'Cookie': cookies,
          'Source-Base-Url': site.origin,
        },
      };
      try {
        return (
          endpoint: endpoint.url,
          result: await _send(
            target,
            token: endpoint.token,
            jsonBody: {...body, 'extensionId': key},
            extraHeaders: extraHeaders,
          ),
        );
      } on MihonRuntimeException catch (error) {
        if (error.statusCode != 409) rethrow;
        if (endpoint.takesUploads) {
          await _upload(endpoint, key, apk);
          return (
            endpoint: endpoint.url,
            result: await _send(
              target,
              token: endpoint.token,
              jsonBody: {...body, 'extensionId': key},
              extraHeaders: extraHeaders,
            ),
          );
        }
        return (
          endpoint: endpoint.url,
          result: await _send(
            target,
            token: endpoint.token,
            jsonBody: {...body, 'data': base64Encode(apk)},
            extraHeaders: extraHeaders,
          ),
        );
      }
    }

    final endpoint = await _readyEndpoint();
    try {
      return await execute(endpoint);
    } on http.ClientException {
      // iOS closes the listener while the app is suspended; the runtime opens
      // a new one when asked to start again.
      _endpoint = null;
      return execute(await _readyEndpoint());
    }
  }

  /// Hands [apk] over as it is, under its hash; Android's runtime takes it
  /// this way and keeps it for its next start.
  Future<void> _upload(_RuntimeEndpoint endpoint, String key, Uint8List apk) =>
      _send(
        endpoint.url.replace(path: '/extension/$key'),
        token: endpoint.token,
        method: 'PUT',
        bytes: apk,
      );

  Future<Object?> _send(
    Uri uri, {
    required String? token,
    Map<String, Object?>? jsonBody,
    Uint8List? bytes,
    Map<String, String> extraHeaders = const {},
    String? method,
  }) async {
    final request =
        http.Request(method ?? (jsonBody == null ? 'GET' : 'POST'), uri)
          ..followRedirects = false
          ..headers.addAll(extraHeaders)
          ..headers['Accept'] = 'application/json';
    if (token != null) request.headers['X-Kuchie-Runtime-Token'] = token;
    if (jsonBody != null) {
      // The runtime's HTTP server reads a body without a charset as ASCII,
      // which garbles non-Latin manga URLs (Chinese, Japanese, Thai...) and
      // sends the extension to pages that do not exist.
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
      request.bodyBytes = utf8.encode(jsonEncode(jsonBody));
    } else if (bytes != null) {
      request.headers['Content-Type'] = 'application/octet-stream';
      request.bodyBytes = bytes;
    }
    // A request that carries the APK makes the runtime load it first.
    final timeout = jsonBody?.containsKey('data') == true
        ? _loadTimeout
        : _timeout;
    final response = await _client.send(request).timeout(timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw MihonRuntimeException(
        'The extension could not complete the request.',
        statusCode: response.statusCode,
        detail: await _errorDetail(response, timeout),
      );
    }
    final received = BytesBuilder(copy: false);
    await for (final chunk in response.stream.timeout(timeout)) {
      if (received.length + chunk.length > _maxResponseBytes) {
        throw const MihonRuntimeException(
          'The extension response is too large.',
        );
      }
      received.add(chunk);
    }
    final body = received.takeBytes();
    if (body.isEmpty && response.statusCode == 204) return null;
    try {
      return body.length < _offMainDecodeBytes
          ? _decodeJson(body)
          : await _decodeJsonOffMain(body);
    } on FormatException {
      throw const MihonRuntimeException('The extension returned invalid data.');
    }
  }

  /// The `error` the runtime sends with a failed call, trimmed to one line.
  static Future<String?> _errorDetail(
    http.StreamedResponse response,
    Duration timeout,
  ) async {
    const limit = 16 * 1024;
    final bytes = BytesBuilder(copy: false);
    try {
      await for (final chunk in response.stream.timeout(timeout)) {
        bytes.add(chunk);
        if (bytes.length >= limit) break;
      }
      final body = jsonDecode(
        utf8.decode(bytes.takeBytes(), allowMalformed: true),
      );
      final error = body is Map ? body['error'] : null;
      if (error is! String) return null;
      // Drop the runtime's wrapping ("canceled due to ...: ") and stack lines.
      var text = error.split('\n').first.trim();
      const wrappers = ['canceled due to ', 'java.io.IOException: '];
      for (final wrapper in wrappers) {
        if (text.startsWith(wrapper)) text = text.substring(wrapper.length);
      }
      if (error.contains('error code: 1010')) text = 'Cloudflare error 1010';
      text = text.replaceAll(RegExp(r'[\x00-\x1F]'), ' ').trim();
      if (text.isEmpty) return null;
      return text.length > 160 ? '${text.substring(0, 160)}…' : text;
    } catch (_) {
      return null;
    }
  }

  static MihonRuntimeSource _parseSource(Map<String, Object?> data) {
    final id = _text(data['id'], max: 20);
    if (!_sourceId.hasMatch(id)) {
      throw const MihonRuntimeException(
        'The extension returned an invalid source.',
      );
    }
    return MihonRuntimeSource(
      id: id,
      name: _text(data['name'], max: 256),
      language: _text(data['lang'], max: 32),
      homepage: _httpUrl(data['baseUrl']),
    );
  }

  static MihonRuntimeManga _parseManga(
    Map<String, Object?> data,
    Uri endpoint, {
    MihonRuntimeManga? listed,
  }) => MihonRuntimeManga(
    locator: switch (_locator(data['url'])) {
      '' when listed != null => listed.locator,
      final locator => locator,
    },
    title:
        _labelOrNull(data['title'], max: 1024) ?? listed?.title ?? 'Untitled',
    description: _optionalText(data['description'], max: 16000),
    cover: _imageUrl(data['thumbnail_url'], endpoint),
    author: _optionalText(data['author'], max: 2048),
    artist: _optionalText(data['artist'], max: 2048),
    status: switch (data['status']) {
      final int status when status >= 0 && status <= 6 => status,
      _ => 0,
    },
    genres: List.unmodifiable(
      _optionalText(data['genre'], max: 4096)
          .split(',')
          .map((genre) => genre.trim())
          .where((genre) => genre.isNotEmpty),
    ),
  );

  static Map<String, String> _mangaPayload(MihonRuntimeManga manga) => {
    'url': manga.locator,
    'title': manga.title,
    if (manga.description.isNotEmpty) 'description': manga.description,
  };

  static MihonRuntimeChapter _parseChapter(
    Map<String, Object?> data,
  ) => MihonRuntimeChapter(
    locator: _chapterLocator(_locator(data['url']), data),
    title:
        _labelOrNull(data['name'], max: 1024) ??
        switch (data['chapter_number']) {
          final num value when value.isFinite && value >= 0 =>
            'Chapter ${value == value.roundToDouble() ? value.toInt() : value}',
          _ => 'Chapter',
        },
    uploadDate: switch (data['date_upload']) {
      final int millis when millis > 0 && millis <= 8640000000000000 =>
        DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true),
      _ => null,
    },
    number: switch (data['chapter_number']) {
      final num value when value.isFinite && value >= 0 => value.toDouble(),
      _ => null,
    },
  );

  static MihonRuntimePage _parsePage(Map<String, Object?> data, Uri endpoint) {
    final url =
        _imageUrl(data['imageUrl'], endpoint) ??
        _imageUrl(data['url'], endpoint);
    if (url == null) {
      throw const MihonRuntimeException(
        'The extension returned an invalid page.',
      );
    }
    final headers = url.host == endpoint.host
        ? const <String, String>{}
        : _parseImageHeaders(data['headers']);
    return MihonRuntimePage(url: url, headers: headers);
  }

  static Map<String, String> _parseImageHeaders(Object? value) {
    if (value is! Map<String, Object?> || value.length > 32) return const {};
    return Map.unmodifiable({
      for (final entry in value.entries)
        if (entry.value case final String text
            when entry.key.length <= 128 &&
                _headerName.hasMatch(entry.key) &&
                !_unsafeImageHeaders.contains(entry.key.toLowerCase()) &&
                text.length <= 8192 &&
                !text.contains('\r') &&
                !text.contains('\n') &&
                !text.contains('\u0000'))
          entry.key: text,
    });
  }

  static Uri? _imageUrl(Object? value, Uri endpoint) {
    final url = _httpUrl(value);
    if (url == null) return null;
    if (url.host == 'localhost' ||
        url.host.endsWith('.localhost') ||
        InternetAddress.tryParse(url.host)?.isLoopback == true) {
      if (url.host != endpoint.host ||
          url.scheme != 'http' ||
          url.port != endpoint.port ||
          url.pathSegments.length != 2 ||
          url.pathSegments.first != 'image' ||
          url.pathSegments.last.isEmpty ||
          url.hasQuery) {
        return null;
      }
    }
    return url;
  }

  static Uri? _httpUrl(Object? value) {
    if (value is! String || value.isEmpty || value.length > 16384) return null;
    final url = Uri.tryParse(value);
    if (url == null ||
        (url.scheme != 'https' && url.scheme != 'http') ||
        !url.hasAuthority ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        url.hasFragment) {
      return null;
    }
    return url;
  }

  static Map<String, Object?> _object(Object? data) {
    if (data is Map<String, Object?>) return data;
    throw const MihonRuntimeException('The extension returned invalid data.');
  }

  static List<Object?> _list(Object? data, {required int limit}) {
    if (data is List<Object?> && data.length <= limit) return data;
    throw const MihonRuntimeException(
      'The extension returned an invalid list.',
    );
  }

  static String _text(Object? value, {required int max}) {
    if (value is String && value.trim().isNotEmpty && value.length <= max) {
      return value;
    }
    throw const MihonRuntimeException('The extension returned invalid text.');
  }

  /// A manga or chapter URL as the extension stores it. Mihon allows an empty
  /// one: single-series sources use the site's front page.
  static String _locator(Object? value) {
    if (value is String && value.length <= 16384) return value;
    throw const MihonRuntimeException('The extension returned invalid text.');
  }

  static String? _labelOrNull(Object? value, {required int max}) {
    if (value is! String || value.trim().isEmpty) return null;
    return value.length <= max ? value : value.substring(0, max);
  }

  static String _optionalText(Object? value, {required int max}) =>
      value is String ? value.substring(0, value.length.clamp(0, max)) : '';
}

typedef _RuntimeAddress = ({Uri url, String? token});
typedef _RuntimeEndpoint = ({Uri url, String? token, bool takesUploads});

/// Replies at least this big are parsed off the UI isolate, as GraphQL ones
/// are (`kOffMainDecodeBytes`).
const _offMainDecodeBytes = 32 * 1024;

Object? _decodeJson(Uint8List body) => jsonDecode(utf8.decode(body));

/// A page of a source or a long chapter list parsed in a background isolate,
/// so the reply landing does not drop frames. A top-level function, so the
/// isolate gets only [body].
Future<Object?> _decodeJsonOffMain(Uint8List body) =>
    Isolate.run(() => _decodeJson(body));
