import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import 'local_collection_services.dart';
import 'local_reading_stats.dart';

/// What Delete data removes from this iPhone.
typedef LocalEraseChoice = ({
  bool library,
  bool downloads,
  bool extensions,
  bool coversAndCache,
});

/// Per-series keys the Library and Updates keep outside the catalog.
const _libraryPreferencePrefixes = ['local.mangaMeta.', 'local.updates.known.'];

/// Deletes what [choice] names, for a fresh start while sync is off. Nothing
/// is sent anywhere: with sync off there's no server to tell.
///
/// Returns as soon as nothing of it shows anymore; files and cookies go in the
/// background.
Future<void> eraseLocalData(
  LocalCollectionServices services,
  SharedPreferences preferences,
  LocalEraseChoice choice,
) async {
  if (choice.downloads) {
    // Stop queued and running downloads before their folders go.
    await services.downloads.clear();
  }
  if (choice.library || choice.downloads) {
    await services.catalog.erase(
      library: choice.library,
      downloads: choice.downloads,
    );
  }
  if (choice.library) {
    await Future.wait([
      for (final key in preferences.getKeys().toList())
        if (_libraryPreferencePrefixes.any(key.startsWith))
          preferences.remove(key),
    ]);
    await LocalReadingStats.instance.clear();
  }
  if (choice.extensions) {
    await services.sources.clear();
    // A runtime still starting answers seconds later.
    unawaited(services.sources.clearRuntimeCookies().catchError((_) {}));
  }
  if (choice.coversAndCache || choice.extensions) {
    await services.sources.clearCache();
  }
  if (choice.coversAndCache) {
    await services.catalog.clearSourceCovers();
  }
}
