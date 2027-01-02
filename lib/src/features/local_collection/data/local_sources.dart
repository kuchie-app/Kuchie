import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:pointycastle/digests/sha256.dart';
import 'package:pub_semver/pub_semver.dart';

import '../../../utils/discard_folder.dart';
import '../../../utils/platform/platform_runtime.dart';
import '../../browse_center/domain/filter/filter_model.dart';
import 'apk_manifest.dart';
import 'apk_signature.dart';
import 'local_catalog.dart';
import 'local_mihon_runtime.dart';
import 'local_network_settings.dart';
import 'local_source_filters.dart';

part 'local_mihon_store.dart';

/// A repository, package or download that breaks a transport or integrity
/// rule: plain HTTP, a foreign origin, a missing or wrong checksum, or a
/// package that disagrees with its index entry.
class LocalSourceSecurityException extends FormatException {
  const LocalSourceSecurityException(super.message, {this.insecureUrl = false});

  /// The URL itself was refused (not HTTPS, or carried credentials).
  final bool insecureUrl;
}

/// A store that stopped publishing extensions: all it lists are notices
/// telling Mihon readers to update or move to another store.
class LocalSourceRetiredStoreException extends FormatException {
  const LocalSourceRetiredStoreException(
    this.storeName, {
    this.movedToKeiyoushi = false,
  }) : super('The extension store no longer publishes extensions.');

  final String storeName;

  /// The notices point at Keiyoushi, where the extensions now live.
  final bool movedToKeiyoushi;
}

/// An APK that verifies but is not signed with its store's key, or one from a
/// file that no saved store signed. Mihon shows such extensions as untrusted
/// and installs one only after the reader trusts its signer; Kuchie asks the
/// same.
class LocalSourceUntrustedException extends LocalSourceSecurityException {
  const LocalSourceUntrustedException(
    this.signer, {
    required this.name,
    required this.version,
    this.store,
  }) : super('The extension is not signed by its store.');

  /// SHA-256 of the APK's signing certificate, to show and to trust.
  final String signer;
  final String name;
  final String version;

  /// Where its store lives; null for an APK from a file.
  final String? store;
}

class LocalSourceRepository {
  LocalSourceRepository._(
    this.url,
    this.name,
    List<LocalSourcePackage> packages, {
    this.signingKey,
  }) : packages = List.unmodifiable(packages);

  final Uri url;
  final String name;
  final List<LocalSourcePackage> packages;

  /// SHA-256 of the certificate a Mihon store signs its APKs with.
  final String? signingKey;
}

class LocalSourcePackage {
  const LocalSourcePackage._({
    required this.id,
    required this.name,
    required this.version,
    required this.language,
    required this.url,
    required this.sha256,
    required this.repository,
    required this.catalogOrigin,
    this.icon,
    this.isNsfw = false,
    this.signingKey,
    this.sourceIds = const {},
    bool mihon = false,
  }) : _mihon = mihon;

  final String id;

  /// The Mihon source ids it serves, when its store lists them.
  final Set<String> sourceIds;
  final String name;
  final String version;
  final String language;
  final Uri url;
  final String? sha256;

  /// The store signing key an APK must be signed with to install.
  final String? signingKey;
  final Uri repository;
  final Uri catalogOrigin;
  final Uri? icon;
  final bool isNsfw;
  final bool _mihon;
}

class LocalExtension {
  const LocalExtension._(
    this._manifest,
    this.enabled,
    this.repository, {
    MihonRuntimeSource? runtimeSource,
  }) : _runtimeSource = runtimeSource;

  final _Manifest _manifest;
  final MihonRuntimeSource? _runtimeSource;
  final bool enabled;
  final Uri? repository;

  String get id => _runtimeSource == null
      ? _manifest.id
      : '${_manifest.id}:${_runtimeSource.id}';
  String get packageId => _manifest.id;
  String get packageName => _manifest.name;
  String get packageLanguage => _manifest.language;
  String get name => _runtimeSource?.name ?? _manifest.name;

  /// [name], with the language behind it as the server writes it when the
  /// extension has several sources of that name.
  String get displayName {
    final source = _runtimeSource;
    final shared =
        source != null &&
        source.language.isNotEmpty &&
        _manifest.runtimeSources.any(
          (other) => other.id != source.id && other.name == source.name,
        );
    return shared ? '$name (${source.language.toUpperCase()})' : name;
  }

  String get version => _manifest.version;
  String get language => _runtimeSource?.language ?? _manifest.language;
  Uri get catalogOrigin => Uri.parse(_manifest.catalog.origin);
  List<Uri> get mediaOrigins =>
      _manifest.mediaOrigins.map(Uri.parse).toList(growable: false);
  Uri? get icon => _manifest.icon;
  Uri? get homepage => _runtimeSource?.homepage;
  bool get supportsLatest => _runtimeSource?.supportsLatest ?? false;
  bool get chaptersNewestFirst => _runtimeSource != null;
  bool get isNsfw => _manifest.isNsfw;

  /// APK sources can offer their own settings (Mihon's source preferences).
  bool get canHaveSettings => _runtimeSource != null;
}

typedef LocalSourcePage = ({Uri url, Map<String, String> headers});

class LocalSourceManga {
  const LocalSourceManga._({
    required this.id,
    required this.title,
    required this.description,
    required this.cover,
    this.author = '',
    this.artist = '',
    this.status = 0,
    this.genres = const [],
    required Uri feed,
    required String sourceId,
    required String sourceVersion,
    MihonRuntimeManga? runtimeManga,
  }) : _feed = feed,
       _sourceId = sourceId,
       _sourceVersion = sourceVersion,
       _runtimeManga = runtimeManga;

  final String id;
  final String title;
  final String description;
  final Uri? cover;
  final String author;
  final String artist;
  final int status;
  final List<String> genres;
  final Uri _feed;
  final String _sourceId;
  final String _sourceVersion;
  final MihonRuntimeManga? _runtimeManga;
  Map<String, String> get coverHeaders =>
      _runtimeManga?.coverHeaders ?? const {};
}

/// What a series' page shows of it, as its source last gave it.
typedef LocalSeriesDetails = ({
  String author,
  String artist,
  String description,
  int status,
  List<String> genres,
});

class LocalSourceChapter {
  const LocalSourceChapter._({
    required this.id,
    required this.title,
    required Uri feed,
    required String sourceId,
    required String sourceVersion,
    this.runtimeLocator,
    this.uploadDate,
    this.number,
  }) : _feed = feed,
       _sourceId = sourceId,
       _sourceVersion = sourceVersion;

  final String id;
  final String title;
  final Uri _feed;
  final String _sourceId;
  final String _sourceVersion;
  final String? runtimeLocator;
  final DateTime? uploadDate;
  final double? number;
}

/// Keeps the device's enabled sources and explicit extension installations.
class LocalSources {
  LocalSources(
    Directory root, {
    http.Client? client,
    MihonRuntimeClient? runtime,
    bool allowInsecureLoopback = false,
  }) : _directory = Directory('${root.path}/sources'),
       _client = client ?? http.Client(),
       _runtime =
           runtime ??
           MihonRuntimeClient(
             // Only the app's own runtime gets WebViews and the reader's
             // network settings; tests and other hosts keep their own clients.
             webViewHeaders: isMobileRuntime
                 ? LocalNetworkSettings.instance.runtimeHeaders
                 : null,
             siteCookies: Platform.isIOS
                 ? LocalNetworkSettings.instance.siteCookies
                 : null,
           ),
       _ownsRuntime = runtime == null,
       _ownsClient = client == null,
       _allowInsecureLoopback = allowInsecureLoopback;

  static const _networkTimeout = Duration(seconds: 20);

  /// For a whole extension file. A few MB take longer than [_networkTimeout]
  /// on slow mobile data; only a download that stalls that long is given up.
  static const _apkTimeout = Duration(minutes: 3);
  static const _maxManifestBytes = 128 * 1024;
  static const _maxFeedBytes = 2 * 1024 * 1024;
  static const _maxApkBytes = 16 * 1024 * 1024;
  static const _maxStateBytes = 48 * 1024 * 1024;
  // Mihon sets no limit; this only guards against runaway storage.
  static const _maxRepositories = 256;
  static const _maxPackages = 1000;
  static const _maxInstalled = 512;
  static const _maxCacheEntries = 24;
  // Chapter lists kept for opening a series at once; the oldest go first.
  // Room for a library of 10,000 and the series browsed besides: below the
  // library's size, a library update pushed series out and each then waited
  // for its site. Compressed, a few KB each (around 20 KB as plain JSON).
  static const _maxSavedChapterLists = 15000;

  /// Under 1 KB each compressed, so the same libraries fit.
  static const _maxSavedDetails = 15000;
  static const _extensionFormats = {'kuchie.extension.v1', 'kuchie.mihon.v1'};
  static final _digestPattern = RegExp(r'^[a-f0-9]{64}$');
  static final _idPattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,127}$');
  static final _mihonId = RegExp(r'^-?[0-9]{1,20}$');

  final Directory _directory;
  final http.Client _client;
  final MihonRuntimeClient _runtime;
  final bool _ownsRuntime;
  final bool _ownsClient;
  final bool _allowInsecureLoopback;
  Future<void> _writes = Future.value();
  ({String file, Uint8List bytes})? _cachedApk;

  /// APK files whose checksum already matched this session. Moving between
  /// extensions reads the file again but need not hash it again: the hash
  /// is slow and held up the screen.
  final _verifiedApks = <String>{};
  File get _state => File('${_directory.path}/sources.json');

  void close() {
    if (_ownsClient) _client.close();
    if (_ownsRuntime) _runtime.close();
  }

  /// The stores as last parsed, kept while the saved state is the same one:
  /// Extensions reads them on every visit, and parsing thousands of packages
  /// each time held up the screen.
  ({_SourceState state, Future<List<LocalSourceRepository>> parsed})?
  _repositories;

  Future<List<LocalSourceRepository>> repositories() async {
    final state = await _readState();
    final kept = _repositories;
    if (kept != null && identical(kept.state, state)) return kept.parsed;
    final parsed = () async {
      return List<LocalSourceRepository>.unmodifiable([
        for (final entry in state.repositories.entries)
          await _readRepository(Uri.parse(entry.key), _object(entry.value)),
      ]);
    }();
    _repositories = (state: state, parsed: parsed);
    return parsed;
  }

  Future<List<LocalExtension>> extensions() async {
    final state = await _readState();
    return state.extensions.values.map(_parseInstalled).toList(growable: false);
  }

  Future<void>? _warming;

  /// Removes saved source listings; they are fetched again when needed.
  /// The extension cache folder, for Storage.
  Directory get cacheDirectory => Directory('${_directory.path}/cache');

  Future<void> clearCache() => _serial(() {
    _cacheCounts.clear();
    return discardFolder(cacheDirectory);
  });

  /// Removes every extension with its settings, and every store.
  Future<void> clear() async {
    await _change<void>((state) {
      state.extensions.clear();
      state.preferences.clear();
      state.repositories.clear();
    });
    await _serial(() async {
      _cachedApk = null;
      _verifiedApks.clear();
      await discardFolder(Directory('${_directory.path}/mihon'));
    });
  }

  /// Clears the cookies the extension runtime holds for every source.
  Future<void> clearRuntimeCookies() => _runtime.clearCookies();

  /// Boots the extension runtime in the background, so installing or opening
  /// an extension does not wait for it. With [onlyIfInstalled], it boots only
  /// when an enabled Mihon extension is installed.
  Future<void> warmUpRuntime({bool onlyIfInstalled = true}) async {
    if (onlyIfInstalled) {
      final installed = await extensions();
      if (!installed.any(
        (extension) =>
            extension.enabled && extension._manifest.runtimeSources.isNotEmpty,
      )) {
        return;
      }
    }
    await (_warming ??= _runtime.warmUp());
  }

  /// Loads the extensions behind [sourceIds] (most recent first, at most
  /// [limit] of them) into the runtime, so reopening them from History or
  /// Browse skips loading the APK.
  Future<void> preloadRuntimeSources(
    Iterable<String> sourceIds, {
    int limit = 2,
  }) async {
    final installed = await extensions();
    final loaded = <String>{};
    for (final id in sourceIds) {
      if (loaded.length >= limit) break;
      final packageId = id.split(':').first;
      if (loaded.contains(packageId)) continue;
      final extension = installed
          .where(
            (extension) =>
                extension.packageId == packageId &&
                extension.enabled &&
                extension._manifest.apkFingerprint != null,
          )
          .firstOrNull;
      if (extension == null) continue;
      loaded.add(packageId);
      try {
        await _runtime.preload(await _installedApk(extension));
      } on Exception {
        // The next real request reports the problem.
      } on StateError {
        // The APK is missing; opening the source asks to reinstall it.
      }
    }
  }

  Future<List<LocalExtension>> sources() async {
    final installed = await extensions();
    return [
      for (final extension in installed)
        if (extension._manifest.runtimeSources.isEmpty)
          extension
        else
          for (final runtimeSource in extension._manifest.runtimeSources)
            LocalExtension._(
              extension._manifest,
              extension.enabled,
              extension.repository,
              runtimeSource: runtimeSource,
            ),
    ];
  }

  /// The Keiyoushi store, where most retired stores moved their extensions.
  static Uri get keiyoushiIndex => _keiyoushiIndex;

  Future<LocalSourceRepository> addRepository(Uri index) =>
      _storeRepository(index);

  Future<LocalSourceRepository> refreshRepository(Uri index) =>
      _storeRepository(index, refresh: true);

  Future<LocalSourceRepository> _storeRepository(
    Uri index, {
    bool refresh = false,
  }) async {
    final (url, indexData) = await _fetchRepository(_repositoryUrl(index));
    final key = url.toString();
    final repository = await _readRepository(url, indexData);
    return _change((state) {
      final saved = state.repositories[key];
      final existing = saved != null;
      if (refresh && !existing) throw StateError('Repository is not saved.');
      if (!existing && state.repositories.length >= _maxRepositories) {
        throw StateError('This device has too many local repositories.');
      }
      // Like a pinned key: a store that starts signing with another
      // certificate is a different store, not an update.
      if (existing) {
        final previous = _signingKeyOf(url, _object(saved));
        if (previous != null && previous != repository.signingKey) {
          throw const LocalSourceSecurityException(
            'The extension store changed its signing key. Remove it and add '
            'it again if you trust the new key.',
          );
        }
      }
      state.repositories[key] = _repositoryJson(repository);
      return repository;
    });
  }

  /// Downloads a repository index. Kuchie repositories are JSON with the
  /// `kuchie.repository.v1` format on a URL that answers directly; anything
  /// else is read as a Mihon store, which may redirect and may point at
  /// further documents, exactly as Mihon follows them.
  Future<(Uri, Map<String, Object?>)> _fetchRepository(
    Uri url, {
    bool fromPage = false,
  }) async {
    if (url == _keiyoushiIndex) return (url, await _fetchMihonStore(url));
    final (:bytes, :redirected) = await _fetch(
      url,
      _maxMihonStoreBytes,
      redirects: _Redirects.https,
    );
    // A store's web page (such as yuzono.github.io/extensions) links its
    // index through an "Add to Mihon" button; follow that link once.
    if (!fromPage) {
      if (_storeLinkInPage(bytes) case final link?) {
        return _fetchRepository(_repositoryUrl(link), fromPage: true);
      }
    }
    final document = await _decodeMihonDocumentInBackground(bytes);
    if (document is Map<String, Object?> &&
        document['format'] == 'kuchie.repository.v1') {
      if (redirected || bytes.length > _maxFeedBytes) {
        throw const LocalSourceSecurityException(
          'Use a v1 extension package on the repository origin.',
        );
      }
      return (url, document);
    }
    return _readMihonStore(url, document);
  }

  Future<Map<String, Object?>> _fetchMihonStore(Uri url) async {
    final (_, data) = await _readMihonStore(url, await _mihonDocument(url));
    return data;
  }

  Future<Object?> _mihonDocument(Uri url) async {
    final (:bytes, redirected: _) = await _fetch(
      url,
      _maxMihonStoreBytes,
      redirects: _Redirects.https,
    );
    return _decodeMihonDocumentInBackground(bytes);
  }

  /// Mirrors Mihon's ExtensionStoreService.fetchStore.
  Future<(Uri, Map<String, Object?>)> _readMihonStore(
    Uri url,
    Object? document, {
    int depth = 0,
  }) async {
    if (depth > 3) {
      throw const FormatException('The extension store redirects too often.');
    }
    var indexUrl = url;
    ({String name, String signingKey, Uri? indexV2})? legacy;
    if (document is List<Object?>) {
      if (!url.path.endsWith('/index.min.json')) {
        throw const FormatException('Use the store index.min.json URL.');
      }
      indexUrl = url.replace(
        path: '${url.path.substring(0, url.path.length - 15)}/repo.json',
      );
      legacy = _mihonLegacyMeta(await _mihonDocument(indexUrl));
      if (legacy == null) {
        throw const FormatException('The extension store has no repo.json.');
      }
    } else {
      legacy = _mihonLegacyMeta(document);
    }
    if (legacy != null) {
      if (legacy.indexV2 case final v2?) {
        final next = _repositoryUrl(v2);
        if (next == _keiyoushiIndex && url != _keiyoushiIndex) {
          return (next, await _fetchMihonStore(next));
        }
        return _readMihonStore(
          next,
          await _mihonDocument(next),
          depth: depth + 1,
        );
      }
      final base = _mihonBase(indexUrl);
      final list = document is List<Object?>
          ? document
          : await _mihonDocument(base.resolve('index.min.json'));
      if (list is! List<Object?>) {
        throw const FormatException('Invalid extension store index.');
      }
      return (
        url,
        {
          'format': 'kuchie.mihon-store.v1',
          'name': legacy.name,
          'signingKey': legacy.signingKey,
          'extensions': _mihonLegacyPackages(
            _withoutNotices(list, legacy.name),
            base,
          ),
        },
      );
    }
    if (document is! Map<String, Object?>) {
      throw const FormatException('Invalid extension store index.');
    }
    var list = document['extensionList'];
    final listUrl = document['extensionListUrl'];
    if (list == null && listUrl is String) {
      final target = _secureArtifactUri(listUrl);
      if (target == null) {
        throw const LocalSourceSecurityException(
          'Use an HTTPS URL without credentials or fragments.',
          insecureUrl: true,
        );
      }
      final fetched = await _mihonDocument(target);
      // A separate list is the ExtensionList message on its own.
      list = fetched is Map<String, Object?> && fetched['extensions'] != null
          ? fetched
          : fetched is Map<String, Object?>
          ? fetched['extensionList']
          : null;
    }
    if (list is! Map) {
      throw const FormatException('Invalid extension store index.');
    }
    final name = _string(document, 'name', max: 160);
    return (
      url,
      {
        'format': 'kuchie.mihon-store.v1',
        'name': name,
        'signingKey': _mihonSigningKey(document['signingKey']),
        'extensions': _mihonV2Packages(
          _withoutNotices(_list(_object(list), 'extensions', 20000), name),
        ),
      },
    );
  }

  Future<void> removeRepository(Uri index) => _change<void>((state) {
    state.repositories.remove(_repositoryUrl(index).toString());
  });

  /// Installs [package]. An APK whose signer is not the store's key installs
  /// only when [trustSigner] names that signer (the reader agreed) or the
  /// reader trusted this package version and signer before.
  ///
  /// [background] is for installs nobody waits for, a sync's: sources being
  /// read go first.
  Future<LocalExtension> install(
    LocalSourcePackage package, {
    String? trustSigner,
    bool background = false,
  }) async {
    _requirePackage(await _readState(), package);
    if (package._mihon) {
      return _installMihon(
        package,
        trustSigner: trustSigner,
        background: background,
      );
    }
    final bytes = await _download(package.url, _maxManifestBytes);
    if (_sha256(bytes) != package.sha256) {
      throw const LocalSourceSecurityException(
        'Extension package checksum does not match.',
      );
    }
    final manifest = _parseManifest(_decode(bytes), base: package.url);
    if (manifest.id != package.id ||
        manifest.version != package.version ||
        manifest.name != package.name ||
        manifest.language != package.language ||
        manifest.catalog.origin != package.catalogOrigin.toString()) {
      throw const LocalSourceSecurityException(
        'Extension package does not match the repository.',
      );
    }
    return _installManifest(manifest, package: package);
  }

  Future<LocalExtension> _installMihon(
    LocalSourcePackage package, {
    String? trustSigner,
    bool background = false,
  }) async {
    final signingKey = package.signingKey;
    if (signingKey == null) {
      throw StateError('Refresh the extension list and try again.');
    }
    final apk = await _download(
      package.url,
      _maxApkBytes,
      accept: 'application/vnd.android.package-archive',
      redirects: _Redirects.https,
      limit: _apkTimeout,
    );
    return _installApk(
      apk,
      _Manifest(
        id: package.id,
        name: package.name,
        version: package.version,
        language: package.language,
        catalog: package.repository,
        mediaOrigins: const {},
        icon: package.icon,
        isNsfw: package.isNsfw,
      ),
      signingKeys: {signingKey},
      package: package,
      trustSigner: trustSigner,
      background: background,
    );
  }

  /// Installs an APK picked from Files, named by its own manifest. No store
  /// vouches for it, so any saved store's key does; another signer installs
  /// only once the reader trusts it, as for a store's APK.
  Future<LocalExtension> _importApk(File file, {String? trustSigner}) async {
    if (await file.length() > _maxApkBytes) {
      throw const FormatException('Extension package is too large.');
    }
    final apk = await file.readAsBytes();
    final info = await _readApkManifestInBackground(apk);
    final id = info.packageName;
    final version = info.versionName;
    final name = _extensionLabel(
      info.metaData['tachiyomix.name'] ?? info.label ?? '',
    );
    if (!_isMangaPackage(id) ||
        name.length > 160 ||
        !info.metaData.containsKey('tachiyomi.extension.class') ||
        !_validVersion(version) ||
        !_supportedLib(version.substring(0, version.lastIndexOf('.')))) {
      throw const FormatException('This APK is not a supported extension.');
    }
    return _installApk(
      apk,
      _Manifest(
        id: id,
        name: name.trim().isEmpty ? id : name,
        version: version,
        language: 'all',
        // Series are numbered by this origin; most stores share it.
        catalog: _keiyoushiIndex,
        mediaOrigins: const {},
        // 0 is safe, 1 mixed and 2 NSFW; mixed does not count, as in a store.
        // Older extensions only have the flag.
        isNsfw: switch (info.metaData['tachiyomix.contentWarning']) {
          final warning? => warning == '2',
          _ => info.metaData['tachiyomi.extension.nsfw'] == '1',
        },
      ),
      signingKeys: {
        for (final repository in await repositories()) ?repository.signingKey,
      },
      trustSigner: trustSigner,
    );
  }

  /// Installs [apk] as [listed] once its signature verifies and its signer is
  /// one of [signingKeys] or trusted by the reader. Its code first runs after
  /// that, to list its sources.
  Future<LocalExtension> _installApk(
    Uint8List apk,
    _Manifest listed, {
    required Set<String> signingKeys,
    LocalSourcePackage? package,
    String? trustSigner,
    bool background = false,
  }) async {
    final List<String> signers;
    try {
      signers = await _verifyApkSignersInBackground(apk);
    } on ApkSignatureException catch (error) {
      throw LocalSourceSecurityException(error.message);
    }
    final trustKey = '${listed.id}:${listed.version}';
    final signer = signers.last;
    var newlyTrusted = false;
    if (!signers.any(signingKeys.contains)) {
      final trusted = (await _readState()).trusted[trustKey];
      if (trusted != signer && trustSigner != signer) {
        throw LocalSourceUntrustedException(
          signer,
          name: listed.name,
          version: listed.version,
          store: package?.repository.host,
        );
      }
      newlyTrusted = trusted != signer;
    }
    final sources = await _runtime.inspect(
      apk,
      packageName: listed.id,
      background: background,
    );
    if (sources.isEmpty || sources.length > 256) {
      throw const FormatException('The extension has no manga sources.');
    }
    final ids = <String>{};
    if (sources.any(
      (source) => !_mihonId.hasMatch(source.id) || !ids.add(source.id),
    )) {
      throw const FormatException('Invalid manga source identifiers.');
    }
    final languages = {for (final source in sources) source.language};
    final manifest = _Manifest(
      id: listed.id,
      name: listed.name,
      version: listed.version,
      // An APK does not name its language; its sources do.
      language: package == null && languages.length == 1
          ? languages.single
          : listed.language,
      catalog: listed.catalog,
      mediaOrigins: const {},
      icon: listed.icon,
      isNsfw: listed.isNsfw,
      apkFingerprint: _sha256(apk),
      runtimeSources: sources,
    );
    // One that could not be read back would take the whole list with it.
    _parseRuntimeManifest(manifest.toJson());
    try {
      final installed = await _installManifest(
        manifest,
        package: package,
        apk: apk,
      );
      if (newlyTrusted) {
        await _change<void>((state) {
          // Trust covers one version of one package, as in Mihon.
          state.trusted.removeWhere(
            (key, _) => key.startsWith('${listed.id}:'),
          );
          state.trusted[trustKey] = signer;
        });
      }
      return installed;
    } finally {
      await _pruneApks(listed.id);
    }
  }

  Directory _apkDirectory(String id) =>
      Directory('${_directory.path}/mihon/$id');

  File _apkFile(String id, String digest) =>
      File('${_apkDirectory(id).path}/$digest.apk');

  Future<void> _pruneApks(String id) => _serial(() async {
    final directory = _apkDirectory(id);
    final path = (await _readState()).extensions[id];
    final keep = path == null
        ? null
        : _parseInstalled(path)._manifest.apkFingerprint;
    try {
      if (!await directory.exists()) return;
      await for (final entry in directory.list(followLinks: false)) {
        if (entry is File &&
            (keep == null || entry.path != _apkFile(id, keep).path)) {
          if (_cachedApk?.file == entry.path) _cachedApk = null;
          _verifiedApks.remove(entry.path);
          await entry.delete();
        }
      }
    } on FileSystemException {
      // The next update or uninstall can remove an unused package.
    }
  });

  Future<Uint8List> _installedApk(LocalExtension extension) async {
    final file = _apkFile(
      extension.packageId,
      extension._manifest.apkFingerprint!,
    );
    final cached = _cachedApk;
    if (cached?.file == file.path) return cached!.bytes;
    if (!await file.exists() || await file.length() > _maxApkBytes) {
      throw StateError('The extension APK is missing. Install it again.');
    }
    final bytes = await file.readAsBytes();
    if (!_verifiedApks.contains(file.path)) {
      if (await _sha256InBackground(bytes) !=
          extension._manifest.apkFingerprint) {
        throw const FormatException('The installed APK is damaged.');
      }
      _verifiedApks.add(file.path);
    }
    _cachedApk = (file: file.path, bytes: bytes);
    return bytes;
  }

  /// Installs an extension from Files: an APK, or a Kuchie package. An APK
  /// whose signer no saved store vouches for needs [trustSigner], as in
  /// [install].
  Future<LocalExtension> importFile(File file, {String? trustSigner}) async {
    if (file.path.toLowerCase().endsWith('.apk')) {
      return _importApk(file, trustSigner: trustSigner);
    }
    if (!_isPackagePath(file.path)) {
      throw const FormatException(
        'Choose an .apk, .kuchie-source or .json extension package.',
      );
    }
    if (await file.length() > _maxManifestBytes) {
      throw const FormatException('Extension package is too large.');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in file.openRead()) {
      if (bytes.length + chunk.length > _maxManifestBytes) {
        throw const FormatException('Extension package is too large.');
      }
      bytes.add(chunk);
    }
    return _installManifest(_parseManifest(_decode(bytes.takeBytes())));
  }

  Future<LocalExtension> _installManifest(
    _Manifest manifest, {
    LocalSourcePackage? package,
    Uint8List? apk,
  }) => _change((state) async {
    if (package != null) _requirePackage(state, package);
    final old = state.extensions[manifest.id];
    final previous = old == null ? null : _parseInstalled(old);
    final repository = package?.repository;
    if (previous != null &&
        (previous.repository != repository ||
            previous._manifest.catalog.origin != manifest.catalog.origin)) {
      throw StateError('This ID is already installed from a different source.');
    }
    if (previous != null) {
      final comparison = Version.parse(
        manifest.version,
      ).compareTo(Version.parse(previous.version));
      if (comparison < 0) {
        throw StateError('A newer version is already installed.');
      }
      if (comparison == 0) {
        if (apk != null &&
            manifest.apkFingerprint == previous._manifest.apkFingerprint) {
          await _writeApk(manifest, apk);
          return previous;
        }
        final sameManifest =
            jsonEncode(manifest.toJson()) ==
            jsonEncode(previous._manifest.toJson());
        if (!sameManifest) {
          throw StateError('A changed extension must use a newer version.');
        }
        return previous;
      }
    } else if (state.extensions.length >= _maxInstalled) {
      throw StateError('This device has too many installed extensions.');
    }
    if (apk != null) await _writeApk(manifest, apk);
    final installed = LocalExtension._(
      manifest,
      previous?.enabled ?? true,
      repository,
      runtimeSource: manifest.runtimeSources.firstOrNull,
    );
    state.extensions[manifest.id] = _extensionJson(installed);
    return installed;
  });

  Future<void> _writeApk(_Manifest manifest, Uint8List bytes) async {
    final file = _apkFile(manifest.id, manifest.apkFingerprint!);
    await file.parent.create(recursive: true);
    await _atomicWrite(file, bytes);
    _cachedApk = (file: file.path, bytes: bytes);
    // Its fingerprint is the hash of these bytes.
    _verifiedApks.add(file.path);
  }

  String _packageId(String id) => id.split(':').first;

  Future<void> setEnabled(String id, bool enabled) => _change<void>((state) {
    final key = _packageId(id);
    final raw = state.extensions[key];
    if (raw == null) throw StateError('Extension is not installed.');
    final current = _parseInstalled(raw);
    state.extensions[key] = _extensionJson(
      LocalExtension._(current._manifest, enabled, current.repository),
    );
  });

  Future<void> uninstall(String id) async {
    final key = _packageId(id);
    if (!_idPattern.hasMatch(key)) throw ArgumentError.value(id);
    await _change<void>((state) {
      state.extensions.remove(key);
      state.preferences.removeWhere((source, _) => _packageId(source) == key);
    });
    await _pruneApks(key);
  }

  /// The settings an APK source offers, with their current values. Empty for
  /// sources without settings and for non-APK sources.
  Future<List<MihonPreference>> sourcePreferences(String id) async {
    final source = await _enabled(id);
    final runtimeSource = source._runtimeSource;
    if (runtimeSource == null) return const [];
    final preferences = await _runtime.preferences(
      await _installedApk(source),
      runtimeSource,
    );
    await _savePreferences(source.id, preferences);
    return preferences;
  }

  /// Changes one setting and returns every setting afterwards.
  Future<List<MihonPreference>> setSourcePreference(
    String id,
    MihonPreference changed,
  ) async {
    final source = await _enabled(id);
    final runtimeSource = source._runtimeSource;
    if (runtimeSource == null) {
      throw StateError('This source has no settings.');
    }
    final preferences = await _runtime.setPreference(
      await _installedApk(source),
      runtimeSource,
      changed,
    );
    await _savePreferences(source.id, preferences);
    return preferences;
  }

  Future<void> _savePreferences(String id, List<MihonPreference> preferences) =>
      _change<void>((state) {
        if (!state.extensions.containsKey(_packageId(id))) return;
        if (preferences.isEmpty) {
          state.preferences.remove(id);
        } else {
          state.preferences[id] = [
            for (final item in preferences) item.toJson(),
          ];
        }
      });

  static List<MihonPreference> _savedPreferences(
    _SourceState state,
    String id,
  ) {
    final saved = state.preferences[id];
    if (saved is! List) return const [];
    return [for (final entry in saved) ?MihonPreference.tryParse(entry)];
  }

  Future<List<LocalSourceManga>> browse(
    String id, {
    String query = '',
    bool latest = false,
  }) async => (await browsePage(id, query: query, latest: latest)).items;

  /// Each runtime source's filters as last reported, to send changes back.
  final _rawFilters = <String, List<Map<String, Object?>>>{};

  /// The search filters of source [id], empty for sources without any.
  /// [reload] asks the extension again, as Mihon's Reset does.
  Future<List<Filter>> sourceFilters(String id, {bool reload = false}) async {
    final source = await _enabled(id);
    final runtimeSource = source._runtimeSource;
    if (runtimeSource == null) return const [];
    final raw = !reload && _rawFilters[id] != null
        ? _rawFilters[id]!
        : _rawFilters[id] = await _runtime.filters(
            await _installedApk(source),
            runtimeSource,
          );
    return filtersFromRuntime(raw);
  }

  Future<({List<LocalSourceManga> items, bool hasMore})> browsePage(
    String id, {
    String query = '',
    bool latest = false,
    int page = 1,
    List<FilterChange> filters = const [],
    void Function(bool fromCache)? onFreshness,
  }) async {
    if (page < 1) throw ArgumentError.value(page, 'page');
    final source = await _enabled(id);
    final manifest = source._manifest;
    if (source._runtimeSource case final runtimeSource?) {
      final raw = _rawFilters[id];
      final pageResult = await _runtime.browse(
        await _installedApk(source),
        runtimeSource,
        query: query.trim(),
        latest: latest,
        page: page,
        filterList: raw == null || filters.isEmpty
            ? const []
            : runtimeFilterList(raw, filters),
      );
      final ids = <String>{};
      final items = <LocalSourceManga>[];
      for (final manga in pageResult.items) {
        final mangaId = _mihonLocatorId(manga.stableLocator);
        if (!ids.add(mangaId)) continue;
        items.add(
          LocalSourceManga._(
            id: mangaId,
            title: manga.title,
            description: manga.description,
            cover: manga.cover,
            author: manga.author,
            artist: manga.artist,
            status: manga.status,
            genres: manga.genres,
            feed: manifest.catalog,
            sourceId: source.id,
            sourceVersion: source.version,
            runtimeManga: manga,
          ),
        );
      }
      onFreshness?.call(false);
      return (items: items, hasMore: pageResult.hasMore);
    }
    if (page != 1) return (items: <LocalSourceManga>[], hasMore: false);
    final feed = manifest.catalog;
    final keyword = query.trim().toLowerCase();
    final items = await _feed(
      source,
      feed,
      (data) => _catalog(source, data, keyword),
      onFreshness: onFreshness,
    );
    return (items: items, hasMore: false);
  }

  List<LocalSourceManga> _catalog(
    LocalExtension source,
    Map<String, Object?> data,
    String keyword,
  ) {
    final manifest = source._manifest;
    final feed = manifest.catalog;
    final mangas = <LocalSourceManga>[];
    final ids = <String>{};
    for (final value in _list(data, 'manga', 5000)) {
      final entry = _object(value);
      final itemId = _id(entry, 'id');
      if (!ids.add(itemId)) throw const FormatException('Duplicate manga ID.');
      final title = _string(entry, 'title', max: 384);
      final description = entry['description'] == null
          ? ''
          : _string(entry, 'description', max: 12000, allowEmpty: true);
      final chapterFeed = _sourceLink(
        manifest,
        feed,
        _string(entry, 'chapters'),
      );
      final cover = entry['cover'] == null
          ? null
          : _sourceLink(manifest, feed, _string(entry, 'cover'), media: true);
      if (keyword.isEmpty || title.toLowerCase().contains(keyword)) {
        mangas.add(
          LocalSourceManga._(
            id: itemId,
            title: title,
            description: description,
            cover: cover,
            feed: chapterFeed,
            sourceId: source.id,
            sourceVersion: source.version,
          ),
        );
      }
    }
    return mangas;
  }

  LocalSeriesSource seriesReference(
    LocalSourceManga manga, {
    String? sourceName,
  }) => LocalSeriesSource(
    sourceId: manga._sourceId,
    mangaId: manga.id,
    locator: manga._runtimeManga?.locator ?? manga._feed.toString(),
    cover: manga.cover?.scheme == 'https' ? manga.cover : null,
    genres: manga.genres,
    sourceName: sourceName,
  );

  Future<({LocalExtension extension, LocalSourceManga manga})> resolveSeries(
    LocalSeriesSource reference,
    String title,
  ) async {
    final source = await _enabled(reference.sourceId);
    return restoreSeries(source, reference, title);
  }

  ({LocalExtension extension, LocalSourceManga manga}) restoreSeries(
    LocalExtension source,
    LocalSeriesSource reference,
    String title,
  ) {
    if (source.id != reference.sourceId || !source.enabled) {
      throw StateError('The source is unavailable.');
    }
    final runtime = source._runtimeSource != null;
    final runtimeManga = runtime
        ? MihonRuntimeManga(
            locator: reference.locator,
            title: title,
            cover: reference.cover,
          )
        : null;
    if (runtimeManga != null &&
        _mihonLocatorId(runtimeManga.stableLocator) != reference.mangaId) {
      throw const FormatException(
        'The saved manga locator does not match its source.',
      );
    }
    final feed = runtime
        ? source._manifest.catalog
        : _sourceLink(
            source._manifest,
            source._manifest.catalog,
            reference.locator,
          );
    return (
      extension: source,
      manga: LocalSourceManga._(
        id: reference.mangaId,
        title: title,
        description: '',
        cover: reference.cover,
        genres: reference.genres,
        feed: feed,
        sourceId: source.id,
        sourceVersion: source.version,
        runtimeManga: runtimeManga,
      ),
    );
  }

  Future<LocalSourceManga> mangaDetails(
    String id,
    LocalSourceManga manga,
  ) async {
    final original = manga._runtimeManga;
    final source = await _enabled(id);
    _checkSelection(source, manga._sourceId, manga._sourceVersion);
    if (original == null) return manga;
    final details = await _runtime.details(
      await _installedApk(source),
      source._runtimeSource!,
      original,
    );
    final result = MihonRuntimeManga(
      locator: original.locator,
      title: details.title,
      description: details.description.isEmpty
          ? original.description
          : details.description,
      cover: details.cover ?? original.cover,
      coverHeaders: details.cover == null
          ? original.coverHeaders
          : details.coverHeaders,
      author: details.author.isEmpty ? original.author : details.author,
      artist: details.artist.isEmpty ? original.artist : details.artist,
      status: details.status == 0 ? original.status : details.status,
      genres: details.genres.isEmpty ? original.genres : details.genres,
    );
    return LocalSourceManga._(
      id: manga.id,
      title: result.title,
      description: result.description,
      cover: result.cover,
      author: result.author,
      artist: result.artist,
      status: result.status,
      genres: result.genres,
      feed: manga._feed,
      sourceId: manga._sourceId,
      sourceVersion: manga._sourceVersion,
      runtimeManga: result,
    );
  }

  /// The page of [manga] on the source's own site; null when it has none.
  Future<Uri?> mangaPage(String id, LocalSourceManga manga) async {
    final original = manga._runtimeManga;
    final source = await _enabled(id);
    _checkSelection(source, manga._sourceId, manga._sourceVersion);
    if (original == null) return null;
    return _runtime.mangaPage(
      await _installedApk(source),
      source._runtimeSource!,
      original,
    );
  }

  /// The page of [chapter] on the source's own site; null when it has none
  /// or the chapter comes from a feed rather than an extension.
  Future<Uri?> chapterPage(String id, LocalSourceChapter chapter) async {
    final locator = chapter.runtimeLocator;
    if (locator == null || locator.length > 32768) return null;
    final source = await _enabled(id);
    _checkSelection(source, chapter._sourceId, chapter._sourceVersion);
    final runtimeSource = source._runtimeSource;
    if (runtimeSource == null) return null;
    return _runtime.chapterPage(
      await _installedApk(source),
      runtimeSource,
      MihonRuntimeChapter(locator: locator, title: chapter.title),
    );
  }

  File _savedDetailsFile(String seriesId) {
    final key = _sha256(Uint8List.fromList(utf8.encode(seriesId)));
    return File('${_directory.path}/cache/details/$key.json');
  }

  /// The details last saved for series [seriesId], so its page opens with them
  /// at once, before its extension runs or without it; null when there are
  /// none.
  Future<LocalSeriesDetails?> savedDetails(String seriesId) async {
    try {
      final file = _savedDetailsFile(seriesId);
      if (!await file.exists() || await file.length() > _maxFeedBytes) {
        return null;
      }
      final data = jsonDecode(_unpack(await file.readAsBytes())) as Map;
      if (data['v'] != 1 || data['series'] != seriesId) return null;
      return (
        author: data['author'] as String,
        artist: data['artist'] as String,
        description: data['description'] as String,
        status: data['status'] as int,
        genres: List<String>.from(data['genres'] as List),
      );
    } on Object {
      return null;
    }
  }

  Future<void> saveDetails(String seriesId, LocalSourceManga manga) async {
    try {
      final bytes = utf8.encode(
        jsonEncode({
          'v': 1,
          'series': seriesId,
          'author': manga.author,
          'artist': manga.artist,
          'description': manga.description,
          'status': manga.status,
          'genres': manga.genres,
        }),
      );
      if (bytes.length > _maxFeedBytes) return;
      await _writeCache(
        _savedDetailsFile(seriesId),
        _pack(bytes),
        maxEntries: _maxSavedDetails,
      );
    } on Object {
      // Only a head start for the next visit.
    }
  }

  File _savedChaptersFile(LocalExtension source, LocalSourceManga manga) {
    final key = _sha256(Uint8List.fromList(utf8.encode(manga.id)));
    return File('${_directory.path}/cache/chapters/${source.id}-$key.json');
  }

  /// The chapter list [chapters] last fetched for [manga], so a series opens
  /// with it at once; null when there is none. A list from before an
  /// extension update still shows, as in Mihon; opening the series asks the
  /// source again and replaces it.
  Future<List<LocalSourceChapter>?> savedChapters(
    String id,
    LocalSourceManga manga,
  ) async {
    try {
      return await savedChaptersOf(await _enabled(id), manga);
    } on Object {
      return null;
    }
  }

  /// [savedChapters] of [source], an extension [sources] listed. A backup
  /// asks for hundreds of series, and reading the extension state again for
  /// each would take seconds.
  Future<List<LocalSourceChapter>?> savedChaptersOf(
    LocalExtension source,
    LocalSourceManga manga,
  ) async {
    try {
      if (!source.enabled) return null;
      _checkSelection(source, manga._sourceId, manga._sourceVersion);
      final file = _savedChaptersFile(source, manga);
      if (!await file.exists() || await file.length() > _maxFeedBytes) {
        return null;
      }
      final data = jsonDecode(_unpack(await file.readAsBytes())) as Map;
      // Kept across extension updates: the series' chapters rarely move,
      // and the source is asked again whenever the series opens.
      if (data['v'] != 1 || data['manga'] != manga.id) return null;
      return [
        for (final raw in data['chapters'] as List)
          LocalSourceChapter._(
            id: (raw as Map)['id'] as String,
            title: raw['title'] as String,
            feed: Uri.parse(raw['feed'] as String),
            sourceId: source.id,
            sourceVersion: source.version,
            runtimeLocator: raw['locator'] as String?,
            uploadDate: switch (raw['uploaded']) {
              final int ms => DateTime.fromMillisecondsSinceEpoch(ms),
              _ => null,
            },
            number: (raw['number'] as num?)?.toDouble(),
          ),
      ];
    } on Object {
      // Unreadable: the source lists them again.
      return null;
    }
  }

  Future<void> _saveChapters(
    LocalExtension source,
    LocalSourceManga manga,
    List<LocalSourceChapter> chapters,
  ) async {
    try {
      final bytes = utf8.encode(
        jsonEncode({
          'v': 1,
          'manga': manga.id,
          'sourceVersion': source.version,
          'chapters': [
            for (final chapter in chapters)
              {
                'id': chapter.id,
                'title': chapter.title,
                'feed': '${chapter._feed}',
                'locator': ?chapter.runtimeLocator,
                'uploaded': ?chapter.uploadDate?.millisecondsSinceEpoch,
                'number': ?chapter.number,
              },
          ],
        }),
      );
      if (bytes.length > _maxFeedBytes) return;
      await _writeCache(
        _savedChaptersFile(source, manga),
        _pack(bytes),
        maxEntries: _maxSavedChapterLists,
      );
    } on Object {
      // Only a head start for the next visit; the list itself is fine.
    }
  }

  /// A feed that can't be reached answers with its kept copy, which
  /// [onFreshness] tells; a Mihon extension throws.
  Future<List<LocalSourceChapter>> chapters(
    String id,
    LocalSourceManga manga, {
    void Function(bool fromCache)? onFreshness,
  }) async {
    final source = await _enabled(id);
    _checkSelection(source, manga._sourceId, manga._sourceVersion);
    final listed = await _listChapters(source, manga, onFreshness: onFreshness);
    // A source that lists nothing must not wipe the list kept from before.
    if (listed.isNotEmpty) unawaited(_saveChapters(source, manga, listed));
    return listed;
  }

  Future<List<LocalSourceChapter>> _listChapters(
    LocalExtension source,
    LocalSourceManga manga, {
    void Function(bool fromCache)? onFreshness,
  }) async {
    if (source._runtimeSource case final runtimeSource?) {
      final runtimeManga = manga._runtimeManga!;
      final chapters = await _runtime.chapters(
        await _installedApk(source),
        runtimeSource,
        runtimeManga,
      );
      final ids = <String>{};
      final items = <LocalSourceChapter>[];
      for (final chapter in chapters) {
        final chapterId = _mihonLocatorId(chapter.stableLocator);
        if (!ids.add(chapterId)) continue;
        items.add(
          LocalSourceChapter._(
            id: chapterId,
            title: chapter.title,
            feed: source._manifest.catalog,
            sourceId: source.id,
            sourceVersion: source.version,
            runtimeLocator: chapter.locator,
            uploadDate: chapter.uploadDate,
            number: chapter.number,
          ),
        );
      }
      return items;
    }
    return _feed(source, manga._feed, (data) {
      final seen = <String>{};
      return [
        for (final value in _list(data, 'chapters', 5000))
          _chapter(source, manga._feed, _object(value), seen),
      ];
    }, onFreshness: onFreshness);
  }

  LocalSourceChapter _chapter(
    LocalExtension source,
    Uri feed,
    Map<String, Object?> data,
    Set<String> seen,
  ) {
    final id = _id(data, 'id');
    if (!seen.add(id)) throw const FormatException('Duplicate chapter ID.');
    return LocalSourceChapter._(
      id: id,
      title: _string(data, 'title', max: 384),
      feed: _sourceLink(source._manifest, feed, _string(data, 'pages')),
      sourceId: source.id,
      sourceVersion: source.version,
    );
  }

  Future<List<Uri>> pages(String id, LocalSourceChapter chapter) async => [
    for (final page in await chapterPages(id, chapter)) page.url,
  ];

  Future<List<LocalSourcePage>> chapterPages(
    String id,
    LocalSourceChapter chapter,
  ) async {
    final source = await _enabled(id);
    _checkSelection(source, chapter._sourceId, chapter._sourceVersion);
    if (chapter.runtimeLocator case final locator?) {
      return _runtimeChapterPages(source, locator);
    }
    return [
      for (final url in await _feedChapterPages(source, chapter))
        (url: url, headers: const <String, String>{}),
    ];
  }

  Future<List<LocalSourcePage>> refreshChapterPages(
    String sourceId,
    String chapterLocator,
  ) async => _runtimeChapterPages(await _enabled(sourceId), chapterLocator);

  Future<List<LocalSourcePage>> _runtimeChapterPages(
    LocalExtension source,
    String locator,
  ) async {
    final runtimeSource = source._runtimeSource;
    if (runtimeSource == null || locator.length > 32768) {
      throw const FormatException('Invalid chapter locator.');
    }
    final pages = await _runtime.pages(
      await _installedApk(source),
      runtimeSource,
      MihonRuntimeChapter(locator: locator, title: ''),
    );
    if (pages.isEmpty || pages.length > 20000) {
      throw const FormatException('The extension returned no valid pages.');
    }
    return [
      for (final page in pages)
        (
          url: page.url,
          headers: Map<String, String>.unmodifiable(page.headers),
        ),
    ];
  }

  Future<List<Uri>> _feedChapterPages(
    LocalExtension source,
    LocalSourceChapter chapter,
  ) async {
    final data = _decode(await _download(chapter._feed, _maxFeedBytes));
    // As many as a Mihon chapter may have; long webtoons pass 1000.
    final pages = _list(data, 'pages', 20000);
    if (pages.isEmpty) throw const FormatException('The chapter has no pages.');
    return [
      for (final entry in pages)
        if (entry case final String link)
          _sourceLink(source._manifest, chapter._feed, link, media: true)
        else
          throw const FormatException('Invalid chapter page URL.'),
    ];
  }

  /// A Mihon extension's update keeps the titles and chapters listed before
  /// it, as its saved lists do; a feed's links only fit the version that
  /// listed them.
  static void _checkSelection(
    LocalExtension source,
    String id,
    String version,
  ) {
    if (source.id != id ||
        (source._runtimeSource == null && source.version != version)) {
      throw StateError(
        'The source changed. Open the manga from its catalog again.',
      );
    }
  }

  /// Installed extensions as read from the saved state, which is replaced and
  /// never changed in place. An update check asks for one at every title.
  final _installed = Expando<LocalExtension>();

  Future<LocalExtension> _enabled(String id) async {
    final state = await _readState();
    final raw = state.extensions[_packageId(id)];
    if (raw != null) {
      final extension = _installed[raw] ??= _parseInstalled(raw);
      if (extension.enabled) {
        if (extension._runtimeSource == null &&
            (id == extension.id || id == extension.packageId)) {
          return extension;
        }
        // A package ID alone opens its first source, like the listing does.
        final source = id == extension.packageId
            ? extension._runtimeSource
            : extension._manifest.runtimeSources
                  .where(
                    (source) => id == '${extension.packageId}:${source.id}',
                  )
                  .firstOrNull;
        if (source != null) {
          return LocalExtension._(
            extension._manifest,
            true,
            extension.repository,
            runtimeSource: source.withPreferences(
              _savedPreferences(state, '${extension.packageId}:${source.id}'),
            ),
          );
        }
      }
    }
    throw StateError('Extension is missing or disabled.');
  }

  void _requirePackage(_SourceState state, LocalSourcePackage requested) {
    final index = state.repositories[requested.repository.toString()];
    if (index == null) {
      throw StateError('The extension repository was removed.');
    }
    final repo = _parseRepository(requested.repository, _object(index));
    final matches = repo.packages.any(
      (package) =>
          package.id == requested.id &&
          package.version == requested.version &&
          package.url == requested.url &&
          package.sha256 == requested.sha256 &&
          package.catalogOrigin == requested.catalogOrigin &&
          package._mihon == requested._mihon &&
          package.signingKey == requested.signingKey &&
          package.icon == requested.icon &&
          package.isNsfw == requested.isNsfw,
    );
    if (!matches) throw StateError('Refresh the extension list and try again.');
  }

  /// The key a store in Mihon's format signs with; null for Kuchie's own.
  String? _signingKeyOf(Uri url, Map<String, Object?> data) =>
      switch (data['format']) {
        // Saved before stores carried their key; Keiyoushi publishes this one.
        'kuchie.keiyoushi.v2' when url == _keiyoushiIndex =>
          keiyoushiSigningKey,
        'kuchie.mihon-store.v1' => _mihonSigningKey(data['signingKey']),
        _ => null,
      };

  /// [_parseRepository], a few milliseconds at a time: a store can list
  /// thousands of extensions, and the screen has to keep moving meanwhile.
  Future<LocalSourceRepository> _readRepository(
    Uri url,
    Map<String, Object?> data,
  ) async {
    final key = _signingKeyOf(url, data);
    if (key == null) return _parseRepository(url, data);
    final packages = <LocalSourcePackage>[];
    final busy = Stopwatch()..start();
    for (final package in _mihonPackages(url, data, key)) {
      packages.add(package);
      if (busy.elapsedMilliseconds < 4) continue;
      await Future<void>.delayed(Duration.zero);
      busy.reset();
    }
    return _mihonStore(url, data, key, packages);
  }

  LocalSourceRepository _mihonStore(
    Uri url,
    Map<String, Object?> data,
    String key,
    List<LocalSourcePackage> packages,
  ) => LocalSourceRepository._(
    url,
    data['format'] == 'kuchie.keiyoushi.v2'
        ? 'Keiyoushi'
        : _string(data, 'name', max: 160),
    packages,
    signingKey: key,
  );

  Iterable<LocalSourcePackage> _mihonPackages(
    Uri url,
    Map<String, Object?> data,
    String key,
  ) {
    final origin = Uri.parse(url.origin);
    return _list(data, 'extensions', 20000)
        .map(
          (entry) => _parseMihonPackage(
            url,
            _object(entry),
            signingKey: key,
            origin: origin,
          ),
        )
        .nonNulls;
  }

  LocalSourceRepository _parseRepository(Uri url, Map<String, Object?> data) {
    if (_signingKeyOf(url, data) case final key?) {
      return _mihonStore(url, data, key, [..._mihonPackages(url, data, key)]);
    }
    if (data['format'] != 'kuchie.repository.v1') {
      throw const FormatException(
        'Use a Kuchie repository or a Mihon extension store URL.',
      );
    }
    final packages = <LocalSourcePackage>[];
    final seen = <String>{};
    for (final value in _list(data, 'extensions', _maxPackages)) {
      final details = _object(value);
      final id = _id(details, 'id');
      if (!seen.add(id)) throw const FormatException('Duplicate extension ID.');
      final packageUrl = _url(_string(details, 'url'), base: url);
      if (packageUrl.origin != url.origin || !_isPackagePath(packageUrl.path)) {
        throw const LocalSourceSecurityException(
          'Use a v1 extension package on the repository origin.',
        );
      }
      final digest = details['sha256'];
      if (digest is! String || !_digestPattern.hasMatch(digest)) {
        throw const LocalSourceSecurityException(
          'A package is missing its SHA-256 checksum.',
        );
      }
      packages.add(
        LocalSourcePackage._(
          id: id,
          name: _string(details, 'name', max: 160),
          version: _version(details),
          language: _string(details, 'language', max: 32),
          url: packageUrl,
          sha256: digest,
          repository: url,
          catalogOrigin: details['catalogOrigin'] == null
              ? Uri.parse(url.origin)
              : _parseOrigin(_string(details, 'catalogOrigin')),
        ),
      );
    }
    return LocalSourceRepository._(
      url,
      _string(data, 'name', max: 160),
      packages,
    );
  }

  LocalSourcePackage? _parseMihonPackage(
    Uri index,
    Map<String, Object?> data, {
    required String signingKey,
    required Uri origin,
  }) {
    // Kuchie 2.1 and earlier saved an entry it read itself without an APK;
    // refreshing the store lists it again.
    if (data['apk'] == null) return null;
    final id = _id(data, 'id');
    final rawApk = data['apk'];
    final uri = rawApk is String ? _artifactUri(rawApk) : null;
    if (uri == null || !_mihonPackagePattern.hasMatch(id)) {
      throw const FormatException('Invalid extension store package.');
    }
    final rawIcon = data['icon'];
    return LocalSourcePackage._(
      id: id,
      name: _string(data, 'name', max: 160),
      version: _version(data),
      language: _string(data, 'language', max: 32),
      url: uri,
      sha256: null,
      repository: index,
      catalogOrigin: origin,
      icon: rawIcon is String ? _secureArtifactUri(rawIcon) : null,
      mihon: true,
      isNsfw: data['nsfw'] == true,
      signingKey: signingKey,
      sourceIds: {
        if (data['sources'] case final List<Object?> ids)
          for (final id in ids.take(256))
            if (id is String && _mihonId.hasMatch(id)) id,
      },
    );
  }

  _Manifest _parseManifest(Map<String, Object?> data, {Uri? base}) {
    if (data['format'] != 'kuchie.extension.v1') {
      throw const FormatException(
        'This file is not a Kuchie v1 extension. APK and JAR are unsupported.',
      );
    }
    final catalog = _url(_string(data, 'catalog'), base: base);
    final media = <String>{};
    if (data['mediaOrigins'] != null) {
      for (final entry in _list(data, 'mediaOrigins', 8)) {
        if (entry is! String) {
          throw const FormatException('Invalid media origin.');
        }
        media.add(_parseOrigin(entry).toString());
      }
    }
    return _Manifest(
      id: _id(data, 'id'),
      name: _string(data, 'name', max: 160),
      version: _version(data),
      language: _string(data, 'language', max: 32),
      catalog: catalog,
      mediaOrigins: media,
    );
  }

  LocalExtension _parseInstalled(Object? raw) {
    final data = _object(raw);
    final repository = data['repository'] == null
        ? null
        : _url(_string(data, 'repository'));
    final manifest = _object(data['manifest']);
    final _Manifest parsed;
    parsed = switch (manifest['format']) {
      'kuchie.mihon.v1' => _parseRuntimeManifest(manifest),
      _ => _parseManifest(manifest),
    };
    return LocalExtension._(
      parsed,
      data['enabled'] == true,
      repository,
      runtimeSource: parsed.runtimeSources.firstOrNull,
    );
  }

  _Manifest _parseRuntimeManifest(Map<String, Object?> manifest) {
    final id = _id(manifest, 'id');
    final fingerprint = _string(manifest, 'apkFingerprint', max: 64);
    if (!_mihonPackagePattern.hasMatch(id) ||
        !_digestPattern.hasMatch(fingerprint)) {
      throw const FormatException('Invalid installed extension APK.');
    }
    final sources = [
      for (final entry in _list(manifest, 'runtimeSources', 256))
        _parseRuntimeSource(_object(entry)),
    ];
    if (sources.isEmpty) {
      throw const FormatException('The extension has no manga sources.');
    }
    final rawIcon = manifest['icon'];
    return _Manifest(
      id: id,
      name: _string(manifest, 'name', max: 160),
      version: _version(manifest),
      language: _string(manifest, 'language', max: 32),
      catalog: manifest['catalog'] is String
          ? _url(_string(manifest, 'catalog'))
          : _keiyoushiIndex,
      mediaOrigins: const {},
      icon: rawIcon is String ? _secureArtifactUri(rawIcon) : null,
      isNsfw: manifest['nsfw'] == true,
      apkFingerprint: fingerprint,
      runtimeSources: sources,
    );
  }

  MihonRuntimeSource _parseRuntimeSource(Map<String, Object?> data) {
    final id = _string(data, 'id', max: 20);
    if (!_mihonId.hasMatch(id)) {
      throw const FormatException('Invalid manga source identifier.');
    }
    final homepage = data['homepage'];
    return MihonRuntimeSource(
      id: id,
      name: _string(data, 'name', max: 160),
      language: _string(data, 'language', max: 32),
      homepage: homepage is String ? _secureArtifactUri(homepage) : null,
      supportsLatest: data['supportsLatest'] != false,
    );
  }

  Uri _sourceLink(
    _Manifest source,
    Uri base,
    String path, {
    bool media = false,
  }) {
    final target = _url(path, base: base);
    if (target.origin != source.catalog.origin &&
        !(media && source.mediaOrigins.contains(target.origin))) {
      throw const FormatException(
        'Source URL is outside the extension’s allowed origins.',
      );
    }
    return target;
  }

  Uri _url(String input, {Uri? base}) {
    if (input.length > 2048 ||
        input.contains(RegExp(r'[\u0000-\u0020\u007f\\]'))) {
      throw const FormatException('Invalid extension URL.');
    }
    final parsed = Uri.tryParse(input);
    if (parsed == null) throw const FormatException('Invalid extension URL.');
    final url = base?.resolveUri(parsed) ?? parsed;
    final loopback = const {'127.0.0.1', 'localhost', '::1'}.contains(url.host);
    if (!(url.scheme == 'https' ||
            (_allowInsecureLoopback && loopback && url.scheme == 'http')) ||
        !url.hasAuthority ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        url.hasFragment) {
      throw const LocalSourceSecurityException(
        'Use an HTTPS URL without credentials or fragments.',
        insecureUrl: true,
      );
    }
    return url;
  }

  Uri _repositoryUrl(Uri index) {
    if ((index.scheme == 'mihon' && index.host == 'extension-store') ||
        (index.scheme == 'tachiyomi' && index.host == 'add-repo')) {
      final candidate = Uri.tryParse(index.queryParameters['url'] ?? '');
      if (candidate != null && candidate.scheme == 'https') {
        return _repositoryUrl(candidate);
      }
    }
    final url = _url(index.toString());
    return _isKeiyoushiUrl(url) ? _keiyoushiIndex : url;
  }

  /// An APK or icon link: HTTPS, or loopback HTTP in debug builds.
  Uri? _artifactUri(String raw) {
    try {
      return _url(raw);
    } on FormatException {
      return null;
    }
  }

  Uri _parseOrigin(String input) {
    final url = _url(input);
    if ((url.path.isNotEmpty && url.path != '/') || url.hasQuery) {
      throw const FormatException(
        'Extension origins must not include a path or query.',
      );
    }
    return Uri.parse(url.origin);
  }

  Future<Uint8List> _download(
    Uri url,
    int maxBytes, {
    String accept = 'application/json',
    _Redirects redirects = _Redirects.none,
    Duration limit = _networkTimeout,
  }) async => (await _fetch(
    url,
    maxBytes,
    accept: accept,
    redirects: redirects,
    limit: limit,
  )).bytes;

  Future<({Uint8List bytes, bool redirected})> _fetch(
    Uri url,
    int maxBytes, {
    String accept = 'application/json',
    _Redirects redirects = _Redirects.none,
    Duration limit = _networkTimeout,
  }) async {
    final abort = Completer<void>();
    final elapsed = Stopwatch()..start();
    try {
      var current = url;
      http.StreamedResponse response;
      for (var hops = 0; ; hops++) {
        final request =
            http.AbortableRequest('GET', current, abortTrigger: abort.future)
              ..followRedirects = false
              ..headers['Accept'] = accept;
        response = await _client.send(request).timeout(_networkTimeout);
        if (redirects == _Redirects.none ||
            !const {301, 302, 303, 307, 308}.contains(response.statusCode)) {
          break;
        }
        final location = response.headers['location'];
        final next = location == null
            ? null
            : _secureArtifactUri(current.resolve(location).toString());
        if (hops >= 5 || elapsed.elapsed > _networkTimeout || next == null) {
          throw const LocalSourceSecurityException(
            'Untrusted extension download redirect.',
          );
        }
        // Release redirects have no installer payload. Cancel their stream.
        await response.stream.listen(null).cancel();
        current = next;
      }
      final announced = response.contentLength;
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${response.statusCode}', uri: url);
      }
      if (announced != null && announced > maxBytes) {
        throw const FormatException('The extension response is too large.');
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.stream.timeout(_networkTimeout)) {
        if (elapsed.elapsed > limit) {
          throw TimeoutException('Source request timed out.');
        }
        if (bytes.length + chunk.length > maxBytes) {
          throw const FormatException('The extension response is too large.');
        }
        bytes.add(chunk);
      }
      return (bytes: bytes.takeBytes(), redirected: current != url);
    } finally {
      abort.complete();
    }
  }

  Future<T> _feed<T>(
    LocalExtension source,
    Uri url,
    T Function(Map<String, Object?>) parse, {
    void Function(bool fromCache)? onFreshness,
  }) async {
    final cache = _cacheFile(source, url);
    Future<T> readCache() async {
      final data = parse(await _cached(cache));
      onFreshness?.call(true);
      return data;
    }

    final Uint8List bytes;
    try {
      bytes = await _download(url, _maxFeedBytes);
    } on SocketException {
      return readCache();
    } on http.ClientException {
      return readCache();
    } on TimeoutException {
      return readCache();
    }
    final data = parse(_decode(bytes));
    try {
      await _writeCache(cache, bytes);
    } on FileSystemException {
      // Cache is opportunistic. A failed disk write must not hide online content.
    }
    onFreshness?.call(false);
    return data;
  }

  Future<Map<String, Object?>> _cached(File file) async {
    if (await file.exists() && await file.length() <= _maxFeedBytes) {
      return _decode(await file.readAsBytes());
    }
    throw const SocketException(
      'No connection and this source has no saved catalog.',
    );
  }

  File _cacheFile(LocalExtension source, Uri url) {
    final key = _sha256(
      Uint8List.fromList(utf8.encode('${source.id}\n${source.version}\n$url')),
    );
    return File('${_directory.path}/cache/${source.id}-$key.json');
  }

  Future<void> _writeCache(
    File file,
    Uint8List bytes, {
    int maxEntries = _maxCacheEntries,
  }) => _serial(() async {
    final folder = file.parent;
    await folder.create(recursive: true);
    final known = _cacheCounts[folder.path];
    final existed = known != null && await file.exists();
    await _atomicWrite(file, bytes);
    // Counted once, then kept: listing a folder of thousands on each write
    // made a library update slower with every series it saved.
    var count = known == null
        ? (await _cacheFiles(folder)).length
        : existed
        ? known
        : known + 1;
    // Trimmed a tenth below the limit, so the folder is gone through once
    // per many writes rather than at each one.
    if (count > maxEntries) {
      count = await _trimCache(folder, keep: maxEntries - maxEntries ~/ 10);
    }
    _cacheCounts[folder.path] = count;
  });

  @visibleForTesting
  Future<void> writeCacheForTest(
    File file,
    List<int> bytes, {
    required int maxEntries,
  }) => _writeCache(file, Uint8List.fromList(bytes), maxEntries: maxEntries);

  /// Files in each cache folder, as [_writeCache] last counted them.
  final _cacheCounts = <String, int>{};

  static Future<List<File>> _cacheFiles(Directory folder) => folder
      .list(followLinks: false)
      .where((entry) => entry is File)
      .cast<File>()
      .toList();

  /// Deletes the oldest files of [folder] until [keep] are left; returns
  /// how many there are then.
  static Future<int> _trimCache(Directory folder, {required int keep}) async {
    final entries = await _cacheFiles(folder);
    if (entries.length <= keep) return entries.length;
    final modified = await Future.wait([
      for (final entry in entries) entry.lastModified(),
    ]);
    final byAge = List.generate(entries.length, (i) => i)
      ..sort((left, right) => modified[left].compareTo(modified[right]));
    for (final index in byAge.take(entries.length - keep)) {
      await entries[index].delete();
    }
    return keep;
  }

  /// Saved lists and details are stored compressed: a few KB instead of
  /// around 20.
  static Uint8List _pack(List<int> json) =>
      Uint8List.fromList(gzip.encode(json));

  /// [_pack]ed bytes, or plain JSON saved before they were compressed.
  static String _unpack(List<int> bytes) => utf8.decode(
    bytes.length > 1 && bytes[0] == 0x1f && bytes[1] == 0x8b
        ? gzip.decode(bytes)
        : bytes,
  );

  /// The state file as last decoded, with the time and size it had then.
  /// Every extension request reads the state; decoding the whole file each
  /// time held up the screen.
  ({DateTime modified, int size, Future<_SourceState> state})? _stateCache;

  /// The saved state, shared: callers only read it. [_change] works on a
  /// copy of its own.
  Future<_SourceState> _readState() async {
    final stat = await _state.stat();
    if (stat.type == FileSystemEntityType.notFound) {
      _stateCache = null;
      return _SourceState({}, {}, {}, {});
    }
    final cached = _stateCache;
    if (cached != null &&
        cached.modified == stat.modified &&
        cached.size == stat.size) {
      return cached.state;
    }
    // Kept while it is still being read: Library and Browse ask at the same
    // moment when Kuchie opens, and one reading serves both.
    final loading = (
      modified: stat.modified,
      size: stat.size,
      state: _loadState(),
    );
    _stateCache = loading;
    try {
      return await loading.state;
    } on Object {
      if (_stateCache?.state == loading.state) _stateCache = null;
      rethrow;
    }
  }

  Future<_SourceState> _loadState() async {
    final file = _state;
    if (!await file.exists()) return _SourceState({}, {}, {}, {});
    if (await file.length() > _maxStateBytes) {
      throw const FormatException('Saved local extension data is too large.');
    }
    final data = _decode(await file.readAsBytes());
    return _SourceState(
      _object(data['repositories']),
      // An extension installed as something this Kuchie no longer reads
      // counts as not installed; its store offers it again.
      _object(data['extensions'])..removeWhere(
        (_, extension) => !_extensionFormats.contains(
          _object(_object(extension)['manifest'])['format'],
        ),
      ),
      data['preferences'] == null ? {} : _object(data['preferences']),
      data['trusted'] == null ? {} : _object(data['trusted']),
    );
  }

  Future<T> _change<T>(FutureOr<T> Function(_SourceState state) update) =>
      _serial(() async {
        // A copy of its own: a failed change leaves the shared one as saved.
        final state = await _loadState();
        final value = await update(state);
        final bytes = utf8.encode(
          jsonEncode({
            'repositories': state.repositories,
            'extensions': state.extensions,
            if (state.preferences.isNotEmpty) 'preferences': state.preferences,
            if (state.trusted.isNotEmpty) 'trusted': state.trusted,
          }),
        );
        if (bytes.length > _maxStateBytes) {
          throw StateError('Local extension storage is full.');
        }
        await _directory.create(recursive: true);
        _stateCache = null;
        await _atomicWrite(_state, bytes);
        _stateCache = null;
        return value;
      });

  Future<T> _serial<T>(Future<T> Function() operation) {
    final next = _writes.then((_) => operation());
    _writes = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  static Future<void> _atomicWrite(File target, List<int> bytes) async {
    final staging = File('${target.path}.part');
    await staging.writeAsBytes(bytes, flush: true);
    await staging.rename(target.path);
  }
}

class _Manifest {
  const _Manifest({
    required this.id,
    required this.name,
    required this.version,
    required this.language,
    required this.catalog,
    required this.mediaOrigins,
    this.icon,
    this.isNsfw = false,
    this.apkFingerprint,
    this.runtimeSources = const [],
  });

  final String id;
  final String name;
  final String version;
  final String language;
  final Uri catalog;
  final Set<String> mediaOrigins;
  final Uri? icon;
  final bool isNsfw;
  final String? apkFingerprint;
  final List<MihonRuntimeSource> runtimeSources;

  Map<String, Object?> toJson() => {
    'format': apkFingerprint != null
        ? 'kuchie.mihon.v1'
        : 'kuchie.extension.v1',
    'id': id,
    'name': name,
    'version': version,
    'language': language,
    'catalog': catalog.toString(),
    'mediaOrigins': mediaOrigins.toList()..sort(),
    if (apkFingerprint != null) ...{
      'apkFingerprint': apkFingerprint,
      'icon': icon?.toString(),
      'nsfw': isNsfw,
      'runtimeSources': [
        for (final source in runtimeSources)
          {
            'id': source.id,
            'name': source.name,
            'language': source.language,
            'homepage': source.homepage?.toString(),
            'supportsLatest': source.supportsLatest,
          },
      ],
    },
  };
}

/// Which redirects a download may follow.
enum _Redirects {
  /// Kuchie repositories and packages must answer directly.
  none,

  /// Mihon stores and APKs, which the store signing key vouches for.
  https,
}

class _SourceState {
  const _SourceState(
    this.repositories,
    this.extensions,
    this.preferences,
    this.trusted,
  );

  final Map<String, Object?> repositories;
  final Map<String, Object?> extensions;

  /// Extension settings by source ID (`package:sourceId`), as the runtime
  /// last reported them.
  final Map<String, Object?> preferences;

  /// Signers the reader trusted, by `package:version` (Mihon's trusted
  /// extensions).
  final Map<String, Object?> trusted;
}

Map<String, Object?> _repositoryJson(LocalSourceRepository repo) =>
    repo.signingKey != null
    ? {
        'format': 'kuchie.mihon-store.v1',
        'name': repo.name,
        'signingKey': repo.signingKey,
        'extensions': [
          for (final package in repo.packages)
            {
              'id': package.id,
              'name': package.name,
              'version': package.version,
              'language': package.language,
              'apk': package._mihon ? package.url.toString() : null,
              'icon': package.icon?.toString(),
              'nsfw': package.isNsfw,
              if (package.sourceIds.isNotEmpty)
                'sources': package.sourceIds.toList(),
            },
        ],
      }
    : {
        'format': 'kuchie.repository.v1',
        'name': repo.name,
        'extensions': [
          for (final package in repo.packages)
            {
              'id': package.id,
              'name': package.name,
              'version': package.version,
              'language': package.language,
              'url': package.url.toString(),
              'sha256': package.sha256,
              'catalogOrigin': package.catalogOrigin.toString(),
            },
        ],
      };

Map<String, Object?> _extensionJson(LocalExtension extension) => {
  'manifest': extension._manifest.toJson(),
  'enabled': extension.enabled,
  'repository': extension.repository?.toString(),
};

Map<String, Object?> _object(Object? value) {
  if (value is! Map<String, Object?>) {
    throw const FormatException('Expected a JSON object.');
  }
  return value;
}

Map<String, Object?> _decode(Uint8List bytes) =>
    _object(jsonDecode(utf8.decode(bytes)));

List<Object?> _list(Map<String, Object?> data, String key, int max) {
  final value = data[key];
  if (value is! List<Object?> || value.length > max) {
    throw FormatException('Invalid extension field: $key.');
  }
  return value;
}

String _string(
  Map<String, Object?> data,
  String key, {
  int max = 2048,
  bool allowEmpty = false,
}) {
  final value = data[key];
  if (value is! String ||
      (!allowEmpty && value.trim().isEmpty) ||
      value.length > max) {
    throw FormatException('Invalid extension field: $key.');
  }
  return value;
}

String _id(Map<String, Object?> data, String key) {
  final id = _string(data, key, max: 128);
  if (!LocalSources._idPattern.hasMatch(id)) {
    throw const FormatException('Invalid extension identifier.');
  }
  return id;
}

String _version(Map<String, Object?> data) {
  final version = _string(data, 'version', max: 64);
  Version.parse(version);
  return version;
}

String _sha256(Uint8List bytes) => SHA256Digest()
    .process(bytes)
    .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
    .join();

/// [_sha256] off the screen's thread, for an APK of a few megabytes.
Future<String> _sha256InBackground(Uint8List bytes) =>
    Isolate.run(() => _sha256(bytes));

String _mihonLocatorId(String locator) =>
    _sha256(Uint8List.fromList(utf8.encode(locator)));

bool _isPackagePath(String path) {
  final lower = path.toLowerCase();
  return lower.endsWith('.json') || lower.endsWith('.kuchie-source');
}
