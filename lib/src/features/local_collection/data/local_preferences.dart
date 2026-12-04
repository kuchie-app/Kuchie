import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'local_download_queue.dart';

/// Update and download settings for the Local collection. How the library
/// looks (display mode, columns, badges, counts) uses the same settings as
/// a connected server's library, since both draw the same library screen.
class LocalPreferences {
  LocalPreferences._();

  static final instance = LocalPreferences._();

  static const _deleteAfterReadingKey = 'local.downloads.deleteAfterReading';
  static const _downloadConcurrencyKey = 'local.downloads.concurrency';
  static const _backgroundDownloadsKey = 'local.downloads.background';
  static const _skipNotStartedKey = 'local.updates.skipNotStarted';
  static const _skipUnreadKey = 'local.updates.skipUnread';
  static const _excludedCategoriesKey = 'local.updates.excludedCategories';

  /// Removes a saved chapter from this iPhone once it has been read to the
  /// end and the reader closes.
  final deleteAfterReading = ValueNotifier<bool>(false);

  /// How many chapters download at the same time.
  final downloadConcurrency = ValueNotifier<int>(1);

  /// Keeps downloading for the short time iOS allows after leaving Kuchie.
  /// Off pauses the queue as soon as Kuchie goes to the background.
  final backgroundDownloads = ValueNotifier<bool>(true);

  /// Update checks leave out titles with no chapter read yet.
  final skipUpdatingNotStarted = ValueNotifier<bool>(false);

  /// Update checks leave out titles that still have chapters to read.
  final skipUpdatingUnread = ValueNotifier<bool>(false);

  /// Categories whose titles update checks leave out. A title in any other
  /// category, or in none, is still checked.
  final updateExcludedCategories = ValueNotifier<Set<String>>(const {});

  /// Everything the update settings read, to rebuild them on any change.
  late final Listenable updates = Listenable.merge([
    skipUpdatingNotStarted,
    skipUpdatingUnread,
    updateExcludedCategories,
  ]);

  Future<void>? _loading;

  Future<void> load() => _loading ??= () async {
    final prefs = await SharedPreferences.getInstance();
    deleteAfterReading.value = prefs.getBool(_deleteAfterReadingKey) ?? false;
    downloadConcurrency.value = (prefs.getInt(_downloadConcurrencyKey) ?? 1)
        .clamp(1, LocalDownloadQueue.maxConcurrency);
    backgroundDownloads.value = prefs.getBool(_backgroundDownloadsKey) ?? true;
    skipUpdatingNotStarted.value = prefs.getBool(_skipNotStartedKey) ?? false;
    skipUpdatingUnread.value = prefs.getBool(_skipUnreadKey) ?? false;
    updateExcludedCategories.value = Set.unmodifiable(
      prefs.getStringList(_excludedCategoriesKey) ?? const <String>[],
    );
  }();

  Future<void> _setBool(
    String key,
    ValueNotifier<bool> target,
    bool value,
  ) async {
    await load();
    target.value = value;
    await (await SharedPreferences.getInstance()).setBool(key, value);
  }

  Future<void> setSkipUpdatingNotStarted(bool value) =>
      _setBool(_skipNotStartedKey, skipUpdatingNotStarted, value);

  Future<void> setSkipUpdatingUnread(bool value) =>
      _setBool(_skipUnreadKey, skipUpdatingUnread, value);

  Future<void> setUpdateExcludedCategories(Set<String> names) async {
    await load();
    updateExcludedCategories.value = Set.unmodifiable(names);
    await (await SharedPreferences.getInstance()).setStringList(
      _excludedCategoriesKey,
      (names.toList()..sort()),
    );
  }

  Future<void> setDeleteAfterReading(bool value) =>
      _setBool(_deleteAfterReadingKey, deleteAfterReading, value);

  Future<void> setDownloadConcurrency(int value) async {
    await load();
    downloadConcurrency.value = value.clamp(
      1,
      LocalDownloadQueue.maxConcurrency,
    );
    await (await SharedPreferences.getInstance()).setInt(
      _downloadConcurrencyKey,
      downloadConcurrency.value,
    );
  }

  Future<void> setBackgroundDownloads(bool value) =>
      _setBool(_backgroundDownloadsKey, backgroundDownloads, value);
}
