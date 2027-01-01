import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../utils/discard_folder.dart';
import '../../../widgets/cover_cache/cover_cache.dart';
import '../../local_collection/data/local_catalog.dart' show drawnPagesRoot;
import '../../local_collection/data/local_collection_services.dart';

/// What Kuchie keeps on this device, in bytes.
typedef AppStorageUsage = ({
  int downloads,

  /// Chapters a connected server's screens saved here.
  int serverDownloads,
  int covers,
  int cache,
  int backups,

  /// The databases, installed extensions, custom covers and logs.
  int other,
});

extension AppStorageTotal on AppStorageUsage {
  int get total =>
      downloads + serverDownloads + covers + cache + backups + other;
}

/// The whole device's storage, in bytes.
typedef DeviceStorage = ({int total, int free});

const _channel = MethodChannel('kuchie/storage');

/// Null where the system doesn't say.
Future<DeviceStorage?> deviceStorage() async {
  try {
    final data = await _channel.invokeMapMethod<String, int>('capacity');
    return switch (data) {
      {'total': final total, 'free': final free} when total > 0 => (
        total: total,
        free: free,
      ),
      _ => null,
    };
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}

/// Pages read online wait in folders with this name until the next clean-up.
const readerCachePrefix = 'kuchie-reader-';

/// A folder's size and when it last changed.
typedef FolderStats = ({int bytes, DateTime? modified});

/// Measures every folder in [paths]. Runs off the UI thread: a large library
/// is tens of thousands of files.
Future<Map<String, FolderStats>> folderStats(Iterable<String> paths) =>
    compute(_measure, paths.toSet().toList());

Map<String, FolderStats> _measure(List<String> paths) => {
  for (final path in paths)
    path: (bytes: _size(path), modified: _modified(path)),
};

int _size(String path) {
  var total = 0;
  try {
    for (final entry in Directory(path).listSync(followLinks: false)) {
      if (entry is Directory) {
        total += _size(entry.path);
      } else if (entry is File) {
        final size = entry.statSync().size;
        if (size > 0) total += size;
      }
    }
  } on FileSystemException {
    // Missing, or removed while measuring.
  }
  return total;
}

DateTime? _modified(String path) {
  final stat = FileStat.statSync(path);
  return stat.type == FileSystemEntityType.notFound ? null : stat.modified;
}

List<Directory> _readerCacheFolders(Directory temporary) =>
    _folders(temporary, startingWith: readerCachePrefix);

/// Pages read online, and those drawn from imported PDFs.
List<Directory> _pageCacheFolders(Directory temporary) => [
  ..._readerCacheFolders(temporary),
  drawnPagesRoot(temporary),
];

/// Clears the page folders an earlier run left: the reader removes its own
/// only while the app runs. Call at launch; the folders are listed at once,
/// so one the reader opens after this call is kept.
Future<void> discardEarlierReaderFolders({Directory? temporary}) {
  final parent = temporary ?? Directory.systemTemp;
  return _readerCacheFolders(
    parent,
  ).map((folder) => discardFolder(folder, temporary: parent)).wait;
}

List<Directory> _folders(Directory parent, {String startingWith = ''}) {
  try {
    return [
      for (final entry in parent.listSync(followLinks: false))
        if (entry is Directory &&
            p.basename(entry.path).startsWith(startingWith))
          entry,
    ];
  } on FileSystemException {
    return const [];
  }
}

/// Measures everything Kuchie keeps. [support] and [temporary] are the app's
/// own folders unless a test passes others.
Future<AppStorageUsage> measureAppStorage(
  LocalCollectionServices services, {
  Directory? support,
  Directory? temporary,
}) async {
  support ??= await getApplicationSupportDirectory();
  temporary ??= Directory.systemTemp;
  final catalog = services.catalog.sourceCoverDirectory.parent.parent.path;
  final pages = p.join(catalog, 'pages');
  final partial = p.join(catalog, 'downloads');
  final covers = services.catalog.sourceCoverDirectory.path;
  final extensionCache = services.sources.cacheDirectory.path;
  final coverCache = p.join(support.path, 'kuchieCovers');
  // One folder per title; the files beside them are the app's own.
  final server = [
    for (final folder in _folders(Directory(p.join(support.path, 'offline'))))
      folder.path,
  ];
  final backups = p.join(support.path, 'backups');
  final reader = [
    for (final folder in _pageCacheFolders(temporary)) folder.path,
  ];
  // The page cache the Server screens keep in the system's cache folder.
  final pageCache = p.join(support.parent.path, 'Caches', 'libCachedImageData');
  final sizes = await folderStats([
    support.path,
    pages,
    partial,
    covers,
    extensionCache,
    coverCache,
    ...server,
    backups,
    pageCache,
    ...reader,
  ]);
  int of(String path) => sizes[path]?.bytes ?? 0;
  int sum(List<String> paths) =>
      paths.fold(0, (total, path) => total + of(path));
  final downloads = of(pages) + of(partial);
  final supportCache = of(extensionCache) + of(coverCache);
  final named =
      downloads + of(covers) + supportCache + sum(server) + of(backups);
  return (
    downloads: downloads,
    serverDownloads: sum(server),
    covers: of(covers),
    cache: supportCache + of(pageCache) + sum(reader),
    backups: of(backups),
    other: (of(support.path) - named).clamp(0, 1 << 62),
  );
}

/// Deletes what Kuchie can fetch or draw again: covers and pages of the
/// Server screens, pages read online or from PDFs, and the extensions' cache. Downloads, covers
/// kept for the library and settings stay.
Future<void> clearAppCache(
  ProviderContainer container,
  LocalCollectionServices services,
) async {
  PaintingBinding.instance.imageCache
    ..clear()
    ..clearLiveImages();
  await Future.wait([
    services.sources.clearCache(),
    container.read(serverPageCacheManagerProvider).emptyCache(),
    container.read(coverCacheManagerProvider).emptyCache(),
    _pageCacheFolders(Directory.systemTemp).map(discardFolder).wait,
  ]);
}

/// [bytes] as text people compare at a glance.
String formatStorage(int bytes) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  // Decimal units, as iOS Settings counts storage.
  var value = bytes.clamp(0, 1 << 62).toDouble();
  var unit = 0;
  while (value >= 1000 && unit < units.length - 1) {
    value /= 1000;
    unit++;
  }
  final digits = unit == 0 || value >= 100 ? 0 : 1;
  return '${value.toStringAsFixed(digits)} ${units[unit]}';
}
