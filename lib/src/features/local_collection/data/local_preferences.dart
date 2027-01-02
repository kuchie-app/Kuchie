import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'local_download_queue.dart';

/// Update and download settings for the Local collection. How the library
/// looks (display mode, columns, badges, counts) uses the same settings as
/// a connected server's library, since both draw the same library screen.
class LocalPreferences {
  LocalPreferences._();

  @visibleForTesting
  LocalPreferences.forTesting();

  static final instance = LocalPreferences._();

  static const _deleteAfterReadingKey = 'local.downloads.deleteAfterReading';
  static const _downloadConcurrencyKey = 'local.downloads.concurrency';
  static const _backgroundDownloadsKey = 'local.downloads.background';
  static const _skipNotStartedKey = 'local.updates.skipNotStarted';
  static const _skipUnreadKey = 'local.updates.skipUnread';
  static const _refreshMetadataKey = 'local.updates.refreshMetadata';
  static const _excludedCategoriesKey = 'local.updates.excludedCategories';
  static const _autoDownloadKey = 'local.downloads.autoNew';
  static const _autoDownloadSkipUnreadKey = 'local.downloads.autoNewSkipUnread';
  static const _autoDownloadCategoriesKey = 'local.downloads.autoNewCategories';
  static const _autoDownloadLimitKey = 'local.downloads.autoNewLimit';
  static const _categoryOrderKey = 'local.categories.order';
  static const _ownCategoryOrderKey = 'local.categories.ownOrder';
  static const _hiddenCategoriesKey = 'local.categories.hidden';
  static const _serverHiddenCategoriesKey = 'local.categories.serverHidden';

  /// Stands for the Default category in [hiddenCategories]; no category can
  /// be named with an empty string.
  static const defaultCategoryKey = '';

  /// Removes a saved chapter from this iPhone once it has been read to the
  /// end and the reader closes.
  final deleteAfterReading = ValueNotifier<bool>(false);

  /// How many chapters download at the same time.
  static const defaultDownloadConcurrency = 3;
  final downloadConcurrency = ValueNotifier<int>(defaultDownloadConcurrency);

  /// Keeps downloading for the short time iOS allows after leaving Kuchie.
  /// Off pauses the queue as soon as Kuchie goes to the background.
  final backgroundDownloads = ValueNotifier<bool>(true);

  /// Update checks leave out titles with no chapter read yet.
  final skipUpdatingNotStarted = ValueNotifier<bool>(false);

  /// Update checks leave out titles that still have chapters to read.
  final skipUpdatingUnread = ValueNotifier<bool>(false);

  /// Update checks also ask for each title's cover and details.
  final refreshMetadata = ValueNotifier<bool>(false);

  /// Categories whose titles update checks leave out. A title in any other
  /// category, or in none, is still checked.
  final updateExcludedCategories = ValueNotifier<Set<String>>(const {});

  /// An update check that finds new chapters saves them on this iPhone.
  final autoDownloadNew = ValueNotifier<bool>(false);

  /// Auto-download leaves out titles that still have chapters to read.
  final autoDownloadSkipUnread = ValueNotifier<bool>(false);

  /// Categories whose titles auto-download; empty means every title.
  /// [defaultCategoryKey] stands for Default.
  final autoDownloadCategories = ValueNotifier<Set<String>>(const {});

  /// At most this many new chapters of a title are saved per check; 0 saves
  /// them all.
  final autoDownloadLimit = ValueNotifier<int>(0);

  /// Everything the auto-download settings read.
  late final Listenable autoDownload = Listenable.merge([
    autoDownloadNew,
    autoDownloadSkipUnread,
    autoDownloadCategories,
    autoDownloadLimit,
  ]);

  /// The order the user dragged categories into. Names not in it (new ones)
  /// follow in name order.
  final categoryOrder = ValueNotifier<List<String>>(const []);

  /// Categories left out of the library tabs; [defaultCategoryKey] for
  /// Default.
  final hiddenCategories = ValueNotifier<Set<String>>(const {});

  /// Everything the update settings read, to rebuild them on any change.
  late final Listenable updates = Listenable.merge([
    skipUpdatingNotStarted,
    skipUpdatingUnread,
    refreshMetadata,
    updateExcludedCategories,
  ]);

  Future<void>? _loading;

  Future<void> load() => _loading ??= () async {
    final prefs = await SharedPreferences.getInstance();
    deleteAfterReading.value = prefs.getBool(_deleteAfterReadingKey) ?? false;
    downloadConcurrency.value =
        (prefs.getInt(_downloadConcurrencyKey) ?? defaultDownloadConcurrency)
            .clamp(1, LocalDownloadQueue.maxConcurrency);
    backgroundDownloads.value = prefs.getBool(_backgroundDownloadsKey) ?? true;
    skipUpdatingNotStarted.value = prefs.getBool(_skipNotStartedKey) ?? false;
    skipUpdatingUnread.value = prefs.getBool(_skipUnreadKey) ?? false;
    refreshMetadata.value = prefs.getBool(_refreshMetadataKey) ?? false;
    updateExcludedCategories.value = Set.unmodifiable(
      prefs.getStringList(_excludedCategoriesKey) ?? const <String>[],
    );
    autoDownloadNew.value = prefs.getBool(_autoDownloadKey) ?? false;
    autoDownloadSkipUnread.value =
        prefs.getBool(_autoDownloadSkipUnreadKey) ?? false;
    autoDownloadCategories.value = Set.unmodifiable(
      prefs.getStringList(_autoDownloadCategoriesKey) ?? const <String>[],
    );
    autoDownloadLimit.value = prefs.getInt(_autoDownloadLimitKey) ?? 0;
    categoryOrder.value = List.unmodifiable(
      prefs.getStringList(_categoryOrderKey) ?? const <String>[],
    );
    hiddenCategories.value = Set.unmodifiable(
      prefs.getStringList(_hiddenCategoriesKey) ?? const <String>[],
    );
  }();

  /// [dragged] into it by the user: theirs from now on, whatever the
  /// server's is.
  Future<void> setCategoryOrder(
    List<String> names, {
    bool dragged = false,
  }) async {
    await load();
    categoryOrder.value = List.unmodifiable(names);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_categoryOrderKey, names);
    if (dragged) await prefs.setBool(_ownCategoryOrderKey, true);
  }

  /// Takes over how a connected server shows its categories, so the tabs
  /// look the same while it is away: its order unless the user made their
  /// own, and each category it hides or shows again.
  Future<void> followServerCategories({
    required List<String> order,
    required Set<String> hidden,
  }) async {
    await load();
    final prefs = await SharedPreferences.getInstance();
    final own =
        prefs.getBool(_ownCategoryOrderKey) ?? categoryOrder.value.isNotEmpty;
    if (!own && !listEquals(categoryOrder.value, order)) {
      await prefs.setBool(_ownCategoryOrderKey, false);
      await setCategoryOrder(order);
    }
    final before = {...?prefs.getStringList(_serverHiddenCategoriesKey)};
    if (setEquals(before, hidden)) return;
    await prefs.setStringList(
      _serverHiddenCategoriesKey,
      hidden.toList()..sort(),
    );
    for (final name in before.difference(hidden)) {
      await setCategoryHidden(name, false);
    }
    for (final name in hidden.difference(before)) {
      await setCategoryHidden(name, true);
    }
  }

  Future<void> setCategoryHidden(String name, bool hidden) async {
    await load();
    final next = {...hiddenCategories.value};
    hidden ? next.add(name) : next.remove(name);
    hiddenCategories.value = Set.unmodifiable(next);
    await (await SharedPreferences.getInstance()).setStringList(
      _hiddenCategoriesKey,
      next.toList()..sort(),
    );
  }

  /// Keeps a renamed category's place, visibility and update choice.
  Future<void> renameCategory(String from, String to) async {
    await load();
    String swap(String name) => name == from ? to : name;
    await setCategoryOrder(categoryOrder.value.map(swap).toList());
    if (hiddenCategories.value.contains(from)) {
      await setCategoryHidden(from, false);
      await setCategoryHidden(to, true);
    }
    if (updateExcludedCategories.value.contains(from)) {
      await setUpdateExcludedCategories(
        updateExcludedCategories.value.map(swap).toSet(),
      );
    }
    if (autoDownloadCategories.value.contains(from)) {
      await setAutoDownloadCategories(
        autoDownloadCategories.value.map(swap).toSet(),
      );
    }
  }

  /// Drops a deleted category from every list that names it.
  Future<void> forgetCategory(String name) async {
    await load();
    await setCategoryOrder([
      for (final known in categoryOrder.value)
        if (known != name) known,
    ]);
    await setCategoryHidden(name, false);
    if (updateExcludedCategories.value.contains(name)) {
      await setUpdateExcludedCategories(
        updateExcludedCategories.value.difference({name}),
      );
    }
    if (autoDownloadCategories.value.contains(name)) {
      await setAutoDownloadCategories(
        autoDownloadCategories.value.difference({name}),
      );
    }
  }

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

  Future<void> setRefreshMetadata(bool value) =>
      _setBool(_refreshMetadataKey, refreshMetadata, value);

  Future<void> setUpdateExcludedCategories(Set<String> names) async {
    await load();
    updateExcludedCategories.value = Set.unmodifiable(names);
    await (await SharedPreferences.getInstance()).setStringList(
      _excludedCategoriesKey,
      (names.toList()..sort()),
    );
  }

  Future<void> setAutoDownloadNew(bool value) =>
      _setBool(_autoDownloadKey, autoDownloadNew, value);

  Future<void> setAutoDownloadSkipUnread(bool value) =>
      _setBool(_autoDownloadSkipUnreadKey, autoDownloadSkipUnread, value);

  Future<void> setAutoDownloadCategories(Set<String> names) async {
    await load();
    autoDownloadCategories.value = Set.unmodifiable(names);
    await (await SharedPreferences.getInstance()).setStringList(
      _autoDownloadCategoriesKey,
      (names.toList()..sort()),
    );
  }

  Future<void> setAutoDownloadLimit(int value) async {
    await load();
    autoDownloadLimit.value = value;
    await (await SharedPreferences.getInstance()).setInt(
      _autoDownloadLimitKey,
      value,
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
