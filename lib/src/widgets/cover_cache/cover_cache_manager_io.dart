// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:io' as io;

import 'package:file/file.dart' hide FileSystem;
import 'package:file/local.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../utils/avif/avif_file_io.dart';
import '../../utils/network/timeout_http_client.dart';
import 'cover_cache.dart' show coverCacheClears, coverVersionMark;

export '../../utils/avif/avif_header.dart' show isAvifHeader;

const _transcoderChannel = MethodChannel('kuchie/image_transcoder');
final _inFlightFileTranscodes = <String, Future<void>>{};
final _failedFileTranscodes = <String, io.FileStat>{};
Future<bool>? _androidSupportsAvifDecode;

Future<bool> _loadAndroidSupportsAvifDecode() async {
  try {
    final sdkInt = await _transcoderChannel.invokeMethod<int>('sdkInt');
    return (sdkInt ?? 0) >= 31;
  } catch (_) {
    return false;
  }
}

Future<void> _transcodeAvif(io.File file) async {
  final path = file.path;
  io.FileStat stat;
  try {
    if (!await file.exists()) return;
    stat = await file.stat();
  } catch (_) {
    return;
  }
  final failed = _failedFileTranscodes[path];
  if (failed != null && sameFileStat(failed, stat)) {
    return;
  }
  try {
    if (!io.Platform.isAndroid) {
      if (await transcodeAvifFileToPng(file)) {
        _failedFileTranscodes.remove(path);
      } else {
        _failedFileTranscodes[path] = stat;
      }
      return;
    }
    if (!await isAvifFile(file)) {
      _failedFileTranscodes.remove(path);
      return;
    }
    final supported = await (_androidSupportsAvifDecode ??=
        _loadAndroidSupportsAvifDecode());
    if (!supported) return;
    final converted = await _transcoderChannel.invokeMethod<bool>(
      'transcodeFileToJpeg',
      {'path': path},
    );
    if (converted == true) {
      _failedFileTranscodes.remove(path);
    } else {
      _failedFileTranscodes[path] = stat;
    }
  } catch (_) {
    _failedFileTranscodes[path] = stat;
  }
}

Future<void> _transcodeAvifIfNeeded(io.File file) {
  if (!io.Platform.isAndroid && !io.Platform.isLinux) {
    return Future.value();
  }
  return transcodeAvifInFlight(file.path, () => _transcodeAvif(file));
}

@visibleForTesting
Future<void> transcodeAvifInFlight(
  String path,
  Future<void> Function() transcode,
) {
  return _inFlightFileTranscodes[path] ??= transcode().whenComplete(() {
    _inFlightFileTranscodes.remove(path);
  });
}

Future<FileInfo> _transcodeAvifInfo(FileInfo info) async {
  await _transcodeAvifIfNeeded(io.File(info.file.path));
  return info;
}

/// The package's own client waits forever: ten downloads cut off while the
/// phone slept held up every cover and page after them. A source behind the
/// server can take long to answer, so the limits are wide.
HttpFileService _imageDownloads() => HttpFileService(
  httpClient: TimeoutHttpClient(
    const Duration(seconds: 90),
    stallTimeout: const Duration(seconds: 45),
  ),
);

CacheManager createServerPageCacheManager() {
  final manager = _serverPageCacheManager;
  if (manager != null) return manager;
  final config = Config(
    DefaultCacheManager.key,
    fileService: _imageDownloads(),
  );
  return _serverPageCacheManager = io.Platform.isLinux
      ? _TranscodingPageCacheManager(config)
      : _ServerPageCacheManager(config);
}

CacheManager? _serverPageCacheManager;

mixin _AvifTranscodingCacheManager on CacheManager {
  @override
  Future<FileInfo?> getFileFromCache(
    String key, {
    bool ignoreMemCache = false,
  }) async {
    final info = await super.getFileFromCache(
      key,
      ignoreMemCache: ignoreMemCache,
    );
    return info == null ? null : await _transcodeAvifInfo(info);
  }

  @override
  Future<File> getSingleFile(
    String url, {
    String? key,
    Map<String, String>? headers,
  }) async {
    final file = await super.getSingleFile(url, key: key, headers: headers);
    await _transcodeAvifIfNeeded(io.File(file.path));
    return file;
  }

  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) async* {
    await for (final response in super.getFileStream(
      url,
      key: key,
      headers: headers,
      withProgress: withProgress,
    )) {
      yield response is FileInfo
          ? await _transcodeAvifInfo(response)
          : response;
    }
  }
}

CacheManager createCoverCacheManager({String? serverOrigin}) =>
    _CoverCacheManager(
      Config(
        'kuchieCovers',
        stalePeriod: const Duration(days: 90),
        maxNrOfCacheObjects: 5000,
        fileSystem: _AppSupportFileSystem('kuchieCovers'),
        fileService: _imageDownloads(),
      ),
    );

class _CoverCacheManager extends CacheManager
    with _AvifTranscodingCacheManager {
  _CoverCacheManager(super.config);

  @override
  Future<void> emptyCache() async {
    coverCacheClears++;
    try {
      await super.emptyCache();
    } finally {
      // One that came in meanwhile may be gone as well.
      coverCacheClears++;
    }
  }

  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) async* {
    final cached = await getFileFromCache(key ?? url);
    if (cached != null) {
      yield cached;
      return;
    }
    try {
      await for (final response in super.getFileStream(
        url,
        key: key,
        headers: headers,
        withProgress: withProgress,
      )) {
        yield response;
      }
    } catch (_) {
      final previous = await _previousVersion(key ?? url);
      if (previous == null) rethrow;
      yield previous;
    }
  }

  Future<List<CacheObject>>? _objects;

  /// The last cover kept for [key]'s series, for when the server can't deliver
  /// the new one. Covers failing together share one look at the list.
  Future<FileInfo?> _previousVersion(String key) async {
    final end = key.indexOf(coverVersionMark);
    if (end < 0) return null;
    final series = key.substring(0, end + coverVersionMark.length);
    try {
      final objects = await (_objects ??= config.repo
          .getAllObjects()
          .whenComplete(() => _objects = null));
      final previous = [
        for (final object in objects)
          if (object.key != key && object.key.startsWith(series)) object,
      ]..sort((a, b) => (b.id ?? 0).compareTo(a.id ?? 0));
      for (final object in previous) {
        final file = await getFileFromCache(object.key);
        if (file != null) return file;
      }
    } catch (_) {}
    return null;
  }
}

@visibleForTesting
CacheManager coverCacheManagerWith(Config config) => _CoverCacheManager(config);

class _ServerPageCacheManager extends CacheManager with ImageCacheManager {
  _ServerPageCacheManager(super.config);
}

class _TranscodingPageCacheManager extends CacheManager
    with _AvifTranscodingCacheManager {
  _TranscodingPageCacheManager(super.config);
}

/// Package IOFileSystem layout rooted in durable application-support.
class _AppSupportFileSystem implements FileSystem {
  _AppSupportFileSystem(this._cacheKey)
    : _fileDir = _createDirectory(_cacheKey);

  final Future<Directory> _fileDir;
  final String _cacheKey;

  static Future<Directory> _createDirectory(String key) async {
    final baseDir = await getApplicationSupportDirectory();
    final directory = const LocalFileSystem().directory(
      p.join(baseDir.path, key),
    );
    await directory.create(recursive: true);
    return directory;
  }

  @override
  Future<File> createFile(String name) async {
    final directory = await _fileDir;
    if (!(await directory.exists())) {
      await _createDirectory(_cacheKey);
    }
    return directory.childFile(name);
  }
}
