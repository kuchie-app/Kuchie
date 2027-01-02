import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pub_semver/pub_semver.dart';

import '../../../global_providers/global_providers.dart';
import '../../account/data/account_permission.dart';
import '../../browse_center/data/extension_repository/extension_repository.dart';
import '../../browse_center/data/extension_store_repository/extension_store_repository.dart';
import '../../browse_center/data/source_repository/source_repository.dart';
import '../../browse_center/domain/extension/extension_model.dart';
import '../../browse_center/domain/extension_store/extension_store_model.dart';
import '../../browse_center/domain/filter/filter_model.dart';
import '../../browse_center/domain/manga_page/manga_page.dart';
import '../../browse_center/domain/source/source_model.dart';
import '../../browse_center/domain/source_preference/source_preference.dart';
import '../../manga_book/data/manga_book/manga_book_repository.dart';
import '../../manga_book/domain/chapter/chapter_bookmarks.dart';
import '../../manga_book/domain/chapter/chapter_model.dart';
import '../../manga_book/domain/chapter_batch/chapter_batch_model.dart';
import '../../manga_book/domain/manga/manga_model.dart';
import '../../manga_book/domain/manga/source_group.dart';
import '../../migration/data/migration_repository.dart';
import '../../migration/domain/chapter_matcher.dart';
import '../../migration/domain/migration_models.dart';
import '../../sync/controller/extension_sync.dart';
import '../../sync/controller/placeholder_adopter.dart';
import '../../tracking/data/local/local_track_store.dart';
import '../../tracking/data/local/local_tracker_repository.dart';
import 'local_catalog.dart';
import 'local_collection_providers.dart';
import 'local_collection_services.dart';
import 'local_library_bridge.dart';
import 'local_mihon_runtime.dart';
import 'local_sources.dart';

/// Browse in Local mode: the Server screens' calls, answered by this
/// iPhone's extensions and stores.
Future<LocalCollectionServices> _servicesOf(Ref ref) =>
    ref.read(localCollectionServicesProvider.future);

const _pinnedKey = 'local.browse.pinnedSources';
const _hiddenKey = 'local.browse.hiddenSources';

Map<String, dynamic> localSourceJson(
  LocalExtension source, {
  bool pinned = false,
  bool hidden = false,
}) => {
  '__typename': 'SourceType',
  'displayName': source.displayName,
  'homeUrl': source.homepage?.toString(),
  'iconUrl': source.icon?.toString() ?? '',
  'id': source.id,
  'isConfigurable': source.canHaveSettings,
  'contentWarning': source.isNsfw ? 'NSFW' : 'SAFE',
  'lang': source.language,
  'name': source.name,
  'supportsLatest': source.supportsLatest,
  'meta': [
    {
      '__typename': 'SourceMetaType',
      'key': kSourcePinnedMetaKey,
      'value': '$pinned',
    },
    {
      '__typename': 'SourceMetaType',
      'key': kSourceHiddenMetaKey,
      'value': '$hidden',
    },
  ],
  'extension': {
    '__typename': 'ExtensionType',
    'pkgName': source.packageId,
    'repo': source.repository?.toString(),
    'isObsolete': false,
  },
};

/// [preference] as the Server's source settings screen reads it.
Map<String, dynamic> localPreferenceJson(MihonPreference preference) =>
    switch (preference.kind) {
      MihonPreferenceKind.checkBox => {
        '__typename': 'CheckBoxPreference',
        'checkBoxValue': preference.checked,
        'summary': preference.summary,
        'checkBoxDefaultValue': false,
        'key': preference.key,
        'checkBoxTitle': preference.title,
      },
      MihonPreferenceKind.toggle => {
        '__typename': 'SwitchPreference',
        'switchValue': preference.checked,
        'summary': preference.summary,
        'key': preference.key,
        'switchDefaultValue': false,
        'switchTitle': preference.title,
      },
      MihonPreferenceKind.text => {
        '__typename': 'EditTextPreference',
        'editTextValue': preference.text,
        'EditTextDefaultValue': null,
        'editTextTitle': preference.title,
        'text': preference.text,
        'summary': preference.summary,
        'key': preference.key,
        'dialogTitle': preference.dialogTitle,
        'dialogMessage': preference.dialogMessage,
      },
      MihonPreferenceKind.list => {
        '__typename': 'ListPreference',
        'listValue': preference.selectedIndex < 0
            ? null
            : preference.entryValues[preference.selectedIndex],
        'listDefaultValue': null,
        'listTitle': preference.title,
        'summary': preference.summary,
        'key': preference.key,
        'entryValues': preference.entryValues,
        'entries': preference.entries,
      },
      MihonPreferenceKind.multiSelect => {
        '__typename': 'MultiSelectListPreference',
        'dialogMessage': preference.dialogMessage,
        'dialogTitle': preference.dialogTitle,
        'multiSelectTitle': preference.title,
        'summary': preference.summary,
        'key': preference.key,
        'entryValues': preference.entryValues,
        'entries': preference.entries,
        'multiSelectDefaultValue': null,
        'multiSelectValue': preference.selectedValues.toList(),
      },
    };

/// [preference] with the Server screen's [change] applied.
MihonPreference applyPreferenceChange(
  MihonPreference preference,
  SourcePreferenceChange change,
) {
  if (change.checkBoxState case final value?) {
    return preference.withChecked(value);
  }
  if (change.switchState case final value?) {
    return preference.withChecked(value);
  }
  if (change.editTextState case final value?) {
    return preference.withText(value);
  }
  if (change.listState case final value?) {
    return preference.withSelectedIndex(preference.entryValues.indexOf(value));
  }
  if (change.multiSelectState case final values?) {
    return preference.withSelectedValues(values.toSet());
  }
  return preference;
}

class LocalBrowseSourceRepository extends SourceRepository {
  LocalBrowseSourceRepository(this._ref, GraphQLClient client)
    : super(client, permissions: _ref.read(accountPermissionGuardProvider));

  final Ref _ref;

  Set<String> _saved(String key) => {
    ...?_ref.read(sharedPreferencesProvider).getStringList(key),
  };

  Future<void> _toggle(String key, String sourceId, bool on) async {
    final saved = _saved(key);
    on ? saved.add(sourceId) : saved.remove(sourceId);
    await _ref
        .read(sharedPreferencesProvider)
        .setStringList(key, saved.toList());
  }

  Future<List<LocalExtension>> _sources() async => [
    for (final source in await (await _servicesOf(_ref)).sources.sources())
      if (source.enabled) source,
  ];

  SourceDto _dto(LocalExtension source) => SourceDto.fromJson(
    localSourceJson(
      source,
      pinned: _saved(_pinnedKey).contains(source.id),
      hidden: _saved(_hiddenKey).contains(source.id),
    ),
  );

  @override
  Future<List<SourceDto>?> getSourceList() async => [
    for (final source in await _sources()) _dto(source),
  ];

  @override
  Future<SourceDto?> getSource(String sourceId) async {
    for (final source in await _sources()) {
      if (source.id == sourceId) return _dto(source);
    }
    return null;
  }

  @override
  Future<MangaPage?> fetchSourceManga({
    required String sourceId,
    required SourceType sourceType,
    required int page,
    String? query,
    List<FilterChange>? filters,
  }) async {
    final services = await _servicesOf(_ref);
    LocalExtension? extension;
    for (final source in await _sources()) {
      if (source.id == sourceId) extension = source;
    }
    if (extension == null) throw StateError('The source is unavailable.');
    final result = await services.sources.browsePage(
      sourceId,
      query: sourceType == SourceType.SEARCH ? query ?? '' : '',
      latest: sourceType == SourceType.LATEST,
      page: page,
      filters: sourceType == SourceType.SEARCH ? filters ?? const [] : const [],
    );
    return MangaPage.fromJson({
      '__typename': 'FetchSourceMangaPayload',
      'hasNextPage': result.hasMore,
      'mangas': [
        for (final manga in result.items)
          localSourceMangaJson(_ref, services, extension, manga),
      ],
    });
  }

  @override
  Future<List<Filter>?> getSourceFilter(String sourceId) async =>
      // Asked anew each time, as a server does: many extensions fetch their
      // genres after the first call and list them from the next.
      (await _servicesOf(_ref)).sources.sourceFilters(sourceId, reload: true);

  @override
  Future<List<SourcePreference>?> getSourcePreference(String sourceId) async =>
      [
        for (final preference in await (await _servicesOf(
          _ref,
        )).sources.sourcePreferences(sourceId))
          SourcePreference.fromJson(localPreferenceJson(preference)),
      ];

  @override
  Future<void> updateSourcePreferenceById(
    String sourceId,
    SourcePreferenceChange change,
  ) async {
    final sources = (await _servicesOf(_ref)).sources;
    final preferences = await sources.sourcePreferences(sourceId);
    if (change.position < 0 || change.position >= preferences.length) return;
    await sources.setSourcePreference(
      sourceId,
      applyPreferenceChange(preferences[change.position], change),
    );
  }

  @override
  Future<void> setSourcePinned(String sourceId, bool pinned) =>
      _toggle(_pinnedKey, sourceId, pinned);

  @override
  Future<void> setSourceHidden(String sourceId, bool hidden) =>
      _toggle(_hiddenKey, sourceId, hidden);
}

/// [manga] of [extension] as the Server screens read a series, numbered and
/// remembered so its series page opens on this iPhone.
Map<String, dynamic> localSourceMangaJson(
  Ref ref,
  LocalCollectionServices services,
  LocalExtension extension,
  LocalSourceManga manga,
) {
  final seriesId = localSourceSeriesId(extension, manga.id);
  final mangaId = localLibraryId(seriesId);
  final known = ref.read(localLibraryIndexProvider).value?.series[mangaId];
  final series =
      known ??
      LocalSeries(
        id: seriesId,
        title: manga.title,
        chapters: const [],
        inLibrary: false,
        source: services.sources.seriesReference(
          manga,
          sourceName: extension.name,
        ),
      );
  ref.read(localBrowsedSeriesProvider)[mangaId] = (
    series: series,
    extension: extension,
    manga: manga,
  );
  final cover = manga.cover;
  if (cover != null && manga.coverHeaders.isNotEmpty) {
    localImageHeaders['$cover'] = manga.coverHeaders;
  }
  final json = localMangaJson(
    series,
    id: mangaId,
    categoryIds: const [],
    extension: extension,
  );
  json
    ..['author'] = manga.author
    ..['artist'] = manga.artist
    ..['description'] = manga.description
    ..['genre'] = manga.genres
    ..['thumbnailUrl'] = cover?.toString()
    ..['status'] = switch (manga.status) {
      1 => 'ONGOING',
      2 => 'COMPLETED',
      3 => 'LICENSED',
      _ => 'UNKNOWN',
    };
  (json['user'] as Map<String, dynamic>)['inLibrary'] = series.inLibrary;
  return json;
}

/// The newest package of each extension the added stores list. One that is
/// [installed] only takes its own store's: another store never updates it,
/// and none updates one from a file.
Map<String, LocalSourcePackage> _newestPackages(
  List<LocalSourceRepository> repositories, {
  Map<String, LocalExtension> installed = const {},
}) {
  final newest = <String, ({LocalSourcePackage package, Version version})>{};
  for (final repository in repositories) {
    for (final package in repository.packages) {
      final here = installed[package.id];
      if (here != null && here.repository != repository.url) continue;
      final version = _version(package.version);
      final known = newest[package.id];
      if (known == null || version > known.version) {
        newest[package.id] = (package: package, version: version);
      }
    }
  }
  return {for (final entry in newest.entries) entry.key: entry.value.package};
}

Version _version(String value) {
  try {
    return Version.parse(value);
  } on FormatException {
    return Version.none;
  }
}

class LocalBrowseExtensionRepository extends ExtensionRepository {
  LocalBrowseExtensionRepository(this._ref, GraphQLClient client)
    : super(client, permissions: _ref.read(accountPermissionGuardProvider));

  final Ref _ref;

  /// When the stores were last asked for their extensions.
  static DateTime? _refreshedAt;

  /// The stores' answer once it is saved, so the list shows it.
  static final _storesRefreshed = StreamController<void>.broadcast();

  @override
  Stream<void> get storesRefreshed => _storesRefreshed.stream;

  Future<void> _refreshStores(LocalSources sources) async {
    final last = _refreshedAt;
    if (last != null && DateTime.now().difference(last).inMinutes < 30) return;
    _refreshedAt = DateTime.now();
    await Future.wait([
      for (final repository in await sources.repositories())
        sources
            .refreshRepository(repository.url)
            .then<void>((_) {})
            .catchError((Object _) {}),
    ]).timeout(const Duration(seconds: 25), onTimeout: () => const []);
  }

  /// Waits for the stores only when nothing of theirs is saved yet. Else
  /// the saved list shows at once and the stores' answer follows: the first
  /// visit to Extensions never waits on the network.
  Future<void> _savedOrRefreshed(LocalSources sources) async {
    final saved = (await sources.repositories()).any(
      (repository) => repository.packages.isNotEmpty,
    );
    final last = _refreshedAt;
    final due = last == null || DateTime.now().difference(last).inMinutes >= 30;
    if (!saved || !due) return _refreshStores(sources);
    unawaited(_refreshStores(sources).then((_) => _storesRefreshed.add(null)));
  }

  @override
  void forgetStoreRefresh() => _refreshedAt = null;

  @override
  Future<List<Extension>?> getExtensionListStream() async {
    final sources = (await _servicesOf(_ref)).sources;
    await _savedOrRefreshed(sources);
    final repositories = await sources.repositories();
    final names = {
      for (final repository in repositories) repository.url: repository.name,
    };
    final installed = await _installed(sources);
    final newest = _newestPackages(repositories, installed: installed);
    Map<String, dynamic> json({
      required String pkgName,
      required String name,
      required String version,
      required String language,
      required bool isNsfw,
      Uri? icon,
      Uri? store,
      LocalExtension? here,
      bool hasUpdate = false,
    }) => {
      '__typename': 'ExtensionType',
      'apkName': null,
      'hasUpdate': hasUpdate,
      'iconUrl': icon?.toString() ?? '',
      'isInstalled': here != null,
      'contentWarning': isNsfw ? 'NSFW' : 'SAFE',
      'isObsolete': false,
      'lang': language,
      'name': name,
      'pkgName': pkgName,
      'versionCodeLong': '0',
      'versionName': here?.version ?? version,
      'storeIndexUrl': store?.toString(),
      'extensionLib': null,
      'extensionStore': store == null
          ? null
          : {
              '__typename': 'ExtensionStoreType',
              'name': names[store] ?? store.host,
              'indexUrl': store.toString(),
            },
    };
    return [
      for (final package in newest.values)
        Extension.fromJson(
          json(
            pkgName: package.id,
            name: package.name,
            version: package.version,
            language: package.language,
            isNsfw: package.isNsfw,
            icon: package.icon,
            store: package.repository,
            here: installed[package.id],
            hasUpdate:
                installed[package.id] != null &&
                _version(package.version) >
                    _version(installed[package.id]!.version),
          ),
        ),
      // Installed from a file, or its store no longer lists it.
      for (final extension in installed.values)
        if (!newest.containsKey(extension.packageId))
          Extension.fromJson(
            json(
              pkgName: extension.packageId,
              name: extension.packageName,
              version: extension.version,
              language: extension.packageLanguage,
              isNsfw: extension.isNsfw,
              icon: extension.icon,
              store: extension.repository,
              here: extension,
            ),
          ),
    ];
  }

  Future<Map<String, LocalExtension>> _installed(LocalSources sources) async =>
      {
        for (final extension in await sources.extensions())
          extension.packageId: extension,
      };

  /// What [pkgName] installs or updates from; null when no store it may come
  /// from lists it.
  Future<LocalSourcePackage?> _package(
    LocalSources sources,
    String pkgName,
  ) async => _newestPackages(
    await sources.repositories(),
    installed: await _installed(sources),
  )[pkgName];

  static Never _unlisted() =>
      throw StateError('No store lists this extension.');

  /// Installs [package]; one signed by a key its store does not publish
  /// asks first, as Mihon's untrusted extensions do.
  Future<LocalExtension?> _install(
    LocalSources sources,
    LocalSourcePackage package, {
    bool ask = true,
  }) => _trusting(
    (signer) => sources.install(package, trustSigner: signer),
    ask: ask,
  );

  /// Runs [install], again with the signer once the reader trusts it; null
  /// when they do not.
  Future<LocalExtension?> _trusting(
    Future<LocalExtension> Function(String? trustSigner) install, {
    bool ask = true,
  }) async {
    try {
      return await install(null);
    } on LocalSourceUntrustedException catch (error) {
      // The Local shell asks; without it (or when told not to ask) the
      // install fails as untrusted.
      final trust = _ref.read(localLibraryActionsProvider).trustExtension;
      if (!ask || trust == null) rethrow;
      if (!await trust(error)) return null;
      return install(error.signer);
    }
  }

  void _installedHere(LocalExtension extension) {
    // One Install: the sync server gets it too while sync is on, and
    // "Needs server" series of this source become regular ones.
    unawaited(
      _ref
          .read(extensionSyncProvider)
          .installedHere(extension.packageId)
          .catchError((Object _) {}),
    );
    unawaited(
      _ref.read(placeholderAdopterProvider).run().catchError((Object _) => 0),
    );
    _ref.invalidate(localLibraryIndexProvider);
  }

  @override
  Future<void> installExtension(String pkgName) async {
    final sources = (await _servicesOf(_ref)).sources;
    final installed = await _install(
      sources,
      await _package(sources, pkgName) ?? _unlisted(),
    );
    if (installed != null) _installedHere(installed);
  }

  @override
  Future<void> updateExtension(String pkgName) async {
    final sources = (await _servicesOf(_ref)).sources;
    await _install(sources, await _package(sources, pkgName) ?? _unlisted());
  }

  @override
  Future<void> updateAllExtensions(
    List<String> ids, {
    void Function(String id)? onStart,
    void Function(String id)? onDone,
  }) async {
    final sources = (await _servicesOf(_ref)).sources;
    Object? failure;
    StackTrace? failureTrace;
    for (final id in ids) {
      onStart?.call(id);
      try {
        final package = await _package(sources, id);
        if (package != null) await _install(sources, package, ask: false);
      } on LocalSourceUntrustedException {
        // Left for its own Update, which asks.
      } catch (error, trace) {
        failure ??= error;
        failureTrace ??= trace;
      }
      onDone?.call(id);
    }
    if (failure != null) Error.throwWithStackTrace(failure, failureTrace!);
  }

  @override
  Future<void> reinstallExtension(
    String pkgName, {
    required bool Function() current,
  }) async {
    final sources = (await _servicesOf(_ref)).sources;
    final extension = (await _installed(sources))[pkgName];
    if (extension != null && extension.repository == null) {
      throw StateError('This extension was installed from a file.');
    }
    // Its own store's, as for an update: another store may number its series
    // differently. Any store's once its own no longer lists it.
    final package =
        await _package(sources, pkgName) ??
        _newestPackages(await sources.repositories())[pkgName] ??
        _unlisted();
    if (!current()) return;
    await uninstallExtension(pkgName);
    if (!current()) return;
    final installed = await _install(sources, package);
    if (installed != null) _installedHere(installed);
  }

  @override
  Future<void> uninstallExtension(String pkgName) async {
    await (await _servicesOf(_ref)).sources.uninstall(pkgName);
    _ref.invalidate(localLibraryIndexProvider);
  }

  @override
  Future<int> getExtensionUpdateCount() async {
    final list = await getExtensionListStream() ?? const [];
    return list.where((extension) => extension.hasUpdate).length;
  }

  @override
  Future<void> installExtensionFile(
    BuildContext context, {
    PlatformFile? file,
  }) async {
    final path = file?.path;
    if (path == null) throw const FormatException('Choose a file.');
    final sources = (await _servicesOf(_ref)).sources;
    final installed = await _trusting(
      (signer) => sources.importFile(File(path), trustSigner: signer),
    );
    // Not trusted: nothing was installed, and the caller must not say it was.
    if (installed == null) {
      throw const LocalSourceSecurityException('The signer is not trusted.');
    }
    _installedHere(installed);
  }
}

class LocalBrowseStoreRepository extends ExtensionStoreRepository {
  LocalBrowseStoreRepository(this._ref, GraphQLClient client)
    : super(client, permissions: _ref.read(accountPermissionGuardProvider));

  final Ref _ref;

  @override
  Future<({List<ExtensionStore> stores, int totalCount})?>
  getExtensionStores() async {
    final repositories = await (await _servicesOf(_ref)).sources.repositories();
    return (
      stores: [
        for (final repository in repositories)
          ExtensionStore.fromJson({
            '__typename': 'ExtensionStoreType',
            'indexUrl': repository.url.toString(),
            'name': repository.name,
            'contactWebsite': repository.url.replace(path: '/').toString(),
            'contactDiscord': null,
          }),
      ],
      totalCount: repositories.length,
    );
  }

  @override
  Future<void> addStore(String indexUrl) async {
    final sources = (await _servicesOf(_ref)).sources;
    try {
      await sources.addRepository(Uri.parse(indexUrl.trim()));
    } on LocalSourceRetiredStoreException catch (error) {
      // Its extensions moved to Keiyoushi: add that store instead.
      if (!error.movedToKeiyoushi) rethrow;
      await sources.addRepository(LocalSources.keiyoushiIndex);
    }
    LocalBrowseExtensionRepository._refreshedAt = null;
  }

  @override
  Future<void> removeStore(String indexUrl) async {
    await (await _servicesOf(
      _ref,
    )).sources.removeRepository(Uri.parse(indexUrl));
    LocalBrowseExtensionRepository._refreshedAt = null;
  }
}

/// Migrate in Local mode: moves a series to another source on this iPhone,
/// carrying its read progress, bookmarks, categories and personal notes, as
/// the Server's migration does.
class LocalMigrationRepository implements MigrationRepository {
  LocalMigrationRepository(this._ref);

  final Ref _ref;

  MangaBookRepository get _books => _ref.read(mangaBookRepositoryProvider);
  SourceRepository get _sources => _ref.read(sourceRepositoryProvider);

  // Rating and tags always move; reader settings when asked, as on a server.
  static const _alwaysMeta = {
    'flutter_rating',
    'flutter_tags',
    // The new series takes the old one's place among combined sources.
    sourceGroupMetaKey,
  };
  static const _readerMeta = {
    'flutter_readerMode',
    'flutter_readerNavigationLayout',
    'flutter_readerPadding',
    'flutter_readerOrientation',
    'flutter_readerTapInvert',
    'flutter_chapterListMode',
  };

  @override
  Future<List<MigrationSource>?> getMigrationSources(
    int mangaId, [
    BuildContext? context,
  ]) async => [
    for (final source in await _sources.getSourceList() ?? const <SourceDto>[])
      MigrationSource(
        id: source.id,
        name: source.displayName,
        lang: source.lang,
        isConfigured: true,
        displayName: source.displayName,
        supportsLatest: source.supportsLatest,
      ),
  ];

  @override
  Future<List<MangaDto>?> searchMangaInSource(
    String sourceId,
    String query, [
    BuildContext? context,
  ]) async => (await _sources.fetchSourceManga(
    sourceId: sourceId,
    sourceType: SourceType.SEARCH,
    page: 1,
    query: query,
  ))?.mangas;

  @override
  Future<MigrationCopyResult> copyMangaData(
    int fromMangaId,
    int toMangaId,
    MigrationOption options, [
    BuildContext? context,
  ]) async {
    final from = await _books.getManga(mangaId: fromMangaId);
    final to = await _books.getManga(mangaId: toMangaId);
    if (from == null || to == null) {
      return const MigrationCopyResult(
        success: false,
        sourceInLibrary: false,
        error: 'The series is no longer here.',
      );
    }
    final warnings = <String>[];
    var hardFailure = false;
    var chapters = 0;
    var categories = 0;
    try {
      await _books.addMangaToLibrary(toMangaId);
    } on Object catch (error) {
      return MigrationCopyResult(
        success: false,
        sourceInLibrary: from.user.inLibrary,
        error: '$error',
      );
    }
    if (options.migrateCategories) {
      final ids = [for (final node in from.categories.nodes) node.id];
      try {
        if (ids.isNotEmpty) {
          await _books.updateMangasCategories([toMangaId], addTo: ids);
          categories = ids.length;
        }
      } on Object catch (error) {
        warnings.add('Category migration failed: $error');
        hardFailure = true;
      }
    }
    if (options.migrateChapters) {
      try {
        ChapterState state(ChapterDto chapter) => ChapterState(
          id: chapter.id,
          chapterNumber: chapter.chapterNumber,
          name: chapter.name,
          isRead: chapter.user.isRead,
          isBookmarked: chapter.user.isBookmarked,
          lastPageRead: chapter.user.lastPageRead,
          bookmarks: chapter.bookmarks,
        );
        final match = matchChapterState(
          source: [
            for (final chapter
                in await _books.getStoredChapterList(fromMangaId) ??
                    const <ChapterDto>[])
              state(chapter),
          ],
          target: [
            for (final chapter
                in await _books.getChapterList(toMangaId) ??
                    const <ChapterDto>[])
              state(chapter),
          ],
        );
        for (final patch in match.patches) {
          await _books.putChapter(
            chapterId: patch.id,
            patch: ChapterChange(
              isRead: patch.isRead,
              isBookmarked: patch.isBookmarked,
              lastPageRead: patch.lastPageRead,
            ),
          );
          if (patch.addBookmarks.isNotEmpty) {
            await _books.changeBookmarks(
              chapterId: patch.id,
              add: patch.addBookmarks,
            );
          }
          chapters++;
        }
        if (match.unmatchedState > 0) {
          warnings.add(
            '${match.unmatchedState} chapters with progress have no match',
          );
          hardFailure = true;
        }
      } on Object catch (error) {
        warnings.add('Chapter migration failed: $error');
        hardFailure = true;
      }
    }
    // Tracker records copy on this iPhone; MAL is not asked. The target's
    // own record stays unless overwriting was chosen.
    var tracking = 0;
    final copiedRecords = <int>[];
    if (options.migrateTracking) {
      final trackers = _ref.read(localTrackerRepositoryProvider);
      final store = LocalTrackStore.instance;
      await store.load();
      final kept = {
        for (final record in store.recordsFor(toMangaId)) record.trackerId,
      };
      for (final record in store.recordsFor(fromMangaId)) {
        if (kept.contains(record.trackerId) &&
            !options.overwriteExistingTracking) {
          warnings.add(
            "Kept the target's existing tracking for tracker ${record.trackerId}.",
          );
          continue;
        }
        try {
          await trackers.bindRecord(
            mangaId: toMangaId,
            trackRecordId: record.id,
          );
          copiedRecords.add(record.id);
          tracking++;
        } on Object catch (error) {
          warnings.add('Tracking migration failed: $error');
          hardFailure = true;
        }
      }
    }
    for (final meta in from.meta) {
      final carry =
          _alwaysMeta.contains(meta.key) ||
          (options.migrateReaderSettings && _readerMeta.contains(meta.key));
      if (!carry) continue;
      try {
        await _books.patchMangaMeta(
          mangaId: toMangaId,
          key: meta.key,
          value: meta.value,
        );
      } on Object catch (error) {
        warnings.add('Could not copy ${meta.key}: $error');
      }
    }
    return MigrationCopyResult(
      success: !hardFailure,
      sourceInLibrary: from.user.inLibrary,
      warnings: warnings,
      migratedChapters: chapters,
      migratedCategories: categories,
      migratedTracking: tracking,
      copiedSourceRecordIds: copiedRecords,
      targetTitle: to.title,
      targetSourceId: to.sourceId,
    );
  }

  @override
  Future<({bool success, List<String> warnings})> removeSourceManga(
    int fromMangaId, {
    List<int> copiedSourceRecordIds = const [],
  }) async {
    try {
      await _books.removeMangaFromLibrary(fromMangaId);
      // Only this iPhone's copy of the record; the entry on MAL stays.
      for (final recordId in copiedSourceRecordIds) {
        await LocalTrackStore.instance.remove(recordId);
      }
      return (success: true, warnings: const <String>[]);
    } on Object catch (error) {
      return (success: false, warnings: ['$error']);
    }
  }

  @override
  Future<MigrationMergePreflight> preflightMerge(
    int fromMangaId,
    int toMangaId,
  ) async => MigrationMergePreflight(
    targetInLibrary:
        (await _books.getManga(mangaId: toMangaId))?.user.inLibrary ?? false,
  );

  @override
  Future<void> cancelMigration() async {
    throw UnimplementedError('Migration cancellation not yet implemented');
  }
}
