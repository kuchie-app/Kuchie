import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../constants/db_keys.dart';
import '../features/about/presentation/about/about_screen.dart';
import '../features/account/presentation/account_codes_screen.dart';
import '../features/account/presentation/manage_users_screen.dart';
import '../features/book_reader/presentation/reader_gate.dart';
import '../features/browse_center/domain/source/source_model.dart';
import '../features/browse_center/presentation/browse/browse_screen.dart';
import '../features/browse_center/presentation/extension/extension_info_screen.dart';
import '../features/browse_center/presentation/extension/extension_screen.dart';
import '../features/browse_center/presentation/extension_store/extension_store_screen.dart';
import '../features/browse_center/presentation/global_search/global_search_screen.dart';
import '../features/browse_center/presentation/source/source_filter_screen.dart';
import '../features/browse_center/presentation/source/source_screen.dart';
import '../features/browse_center/presentation/source_manga_list/source_manga_list_screen.dart';
import '../features/browse_center/presentation/source_preference/source_preference_screen.dart';
import '../features/history/presentation/history_screen.dart';
import '../features/hotkeys/presentation/global_shortcut_host.dart';
import '../features/hotkeys/presentation/hotkeys_settings_screen.dart';
import '../features/library/presentation/category/edit_category_screen.dart';
import '../features/library/presentation/duplicates/library_duplicates_screen.dart';
import '../features/library/presentation/library/library_screen.dart';
import '../features/local_collection/data/local_collection_platform.dart';
import '../features/local_collection/data/local_library_bridge.dart';
import '../features/local_collection/presentation/imported_files_host.dart';
import '../features/local_collection/presentation/local_mode_host.dart';
import '../features/local_collection/presentation/local_mode_screens.dart';
import '../features/manga_book/presentation/downloads/downloads_screen.dart';
import '../features/manga_book/presentation/manga_details/manga_details_screen.dart';
import '../features/manga_book/presentation/reader/reader_screen.dart';
import '../features/manga_book/presentation/recommends/recommends_browse_screen.dart';
import '../features/manga_book/presentation/recommends/recommends_screen.dart';
import '../features/manga_book/presentation/upcoming/upcoming_screen.dart';
import '../features/manga_book/presentation/update_errors/library_update_errors_screen.dart';
import '../features/manga_book/presentation/updates/updates_screen.dart';
import '../features/migration/domain/migration_models.dart';
import '../features/migration/presentation/screens/migration_bulk_config_screen.dart';
import '../features/migration/presentation/screens/migration_bulk_run_screen.dart';
import '../features/migration/presentation/screens/migration_global_search_screen.dart';
import '../features/migration/presentation/screens/migration_source_picker_screen.dart';
import '../features/offline/presentation/offline_settings_screen.dart';
import '../features/onboarding/data/onboarding_complete.dart';
import '../features/onboarding/presentation/onboarding_screen.dart';
import '../features/quick_open/presentation/search_stack/search_stack_screen.dart';
import '../features/settings/presentation/advanced/advanced_screen.dart';
import '../features/settings/presentation/appearance/appearance_screen.dart';
import '../features/settings/presentation/backup/backup_screen.dart';
import '../features/settings/presentation/browse/browse_settings_screen.dart';
import '../features/settings/presentation/connection/connection_screen.dart';
import '../features/settings/presentation/downloads/downloads_settings_screen.dart';
import '../features/settings/presentation/general/general_screen.dart';
import '../features/settings/presentation/library/library_settings_screen.dart';
import '../features/settings/presentation/more/more_screen.dart';
import '../features/settings/presentation/more/more_split_view.dart';
import '../features/settings/presentation/notifications/notifications_settings_screen.dart';
import '../features/settings/presentation/reader/reader_settings_screen.dart';
import '../features/settings/presentation/reader/widgets/reader_general_prefs/reader_general_prefs.dart';
import '../features/settings/presentation/server/server_database_screen.dart';
import '../features/settings/presentation/server/server_images_screen.dart';
import '../features/settings/presentation/server/server_logs_screen.dart';
import '../features/settings/presentation/server/server_network_screen.dart';
import '../features/settings/presentation/server/server_opds_screen.dart';
import '../features/settings/presentation/server/server_screen.dart';
import '../features/settings/presentation/server/server_sign_in_screen.dart';
import '../features/settings/presentation/server/server_web_interface_screen.dart';
import '../features/settings/presentation/server/widget/images/image_conversions.dart';
import '../features/settings/presentation/server/widget/images/image_processing_screen.dart';
import '../features/settings/presentation/settings/settings_pane_scope.dart';
import '../features/settings/presentation/settings/settings_screen.dart';
import '../features/settings/presentation/settings/settings_window.dart';
import '../features/settings/presentation/sync/sync_screen.dart';
import '../features/tracking/presentation/settings/tracking_settings_screen.dart';
import '../utils/extensions/custom_extensions.dart';
import '../utils/motion/reduce_motion.dart';
import '../utils/platform/platform_runtime.dart';
import '../utils/theme/android_theme.dart';
import '../widgets/desktop/desktop_page_frame.dart';
import '../widgets/ios/side_bar.dart';
import '../widgets/shell/detail_navigation_shell_screen.dart';
import '../widgets/shell/nav_tabs_preference.dart';
import '../widgets/shell/navigation_shell_screen.dart';
import 'reader_swipe_back_route.dart';

part 'detail_navigation_page.dart';
part 'router_config.g.dart';
part 'sub_routes/browser_routes.dart';
part 'sub_routes/common_routes.dart';
part 'sub_routes/downloads_routes.dart';
part 'sub_routes/history_routes.dart';
part 'sub_routes/library_routes.dart';
part 'sub_routes/migration_routes.dart';
part 'sub_routes/more_routes.dart';
part 'sub_routes/updates_routes.dart';

final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

final _quickOpenNavigatorKey = GlobalKey<NavigatorState>(
  debugLabel: 'Quick Open',
);

/// The navigator the tab shell and detail pages share. A page pushed here
/// covers the tab bar like a root page, and go_router routes opened from it
/// stack on top of it in order. Routes opened from a root page land under it
/// instead: they look like a dead tap, and back later shows them at random.
NavigatorState detailNavigator(BuildContext context) => uncoveredNavigator(
  context,
  // More on a wide screen: its pages open beside the list.
  MoreSplitScope.navigatorFor(context) ??
      // Settings pages live in the settings window's own navigator, which
      // covers the Quick Open one: a page pushed there opened unseen behind
      // the window and came up once it closed.
      SettingsWindowScope.navigatorOf(context) ??
      _quickOpenNavigatorKey.currentState ??
      Navigator.of(context, rootNavigator: true),
);

/// [chosen], unless it sits in a page of [context]'s own navigator that
/// another page covers (Settings › Translation pushed over the tab shell,
/// from any entry): a page pushed there opened unseen, and the next back
/// closed it and then Translation. Then the page goes on [context]'s own
/// navigator, on top. Only a tap pays for the lookup.
@visibleForTesting
NavigatorState uncoveredNavigator(BuildContext context, NavigatorState chosen) {
  final own = Navigator.maybeOf(context);
  if (own == null || identical(own, chosen)) return chosen;
  final host = ModalRoute.of(chosen.context);
  if (host == null || host.isCurrent) return chosen;
  return identical(host.navigator, own) ? own : chosen;
}

/// The page each [openDetailOnce] key has open; null while it is opening.
final _openDetail = <Object, Route<dynamic>?>{};

/// The pages [openDetailOnce] opened that were closed and still slide away.
final detailPagesLeaving = ValueNotifier<Set<Route<dynamic>>>(const {});

/// Whether such a page still slides off the one under it in [navigator].
/// Until it is gone a back was meant for it, not for the page under it.
bool detailPageLeaves(NavigatorState? navigator) =>
    navigator != null &&
    detailPagesLeaving.value.any(
      (route) => identical(route.navigator, navigator),
    );

/// Opens [route] on the [detailNavigator] once for [key]: more taps while
/// that page is opening or still open do nothing. A page that is slow to open
/// the first time otherwise got pushed again for every tap, and the copies
/// then came up one after another.
Future<T?> openDetailOnce<T>(
  BuildContext context,
  Object key,
  FutureOr<Route<T>?> Function() route,
) async {
  if (_openDetail.containsKey(key)) {
    final open = _openDetail[key];
    // A page whose navigator went away is no longer open.
    if (open == null || open.isActive) return null;
  }
  _openDetail[key] = null;
  Route<T>? next;
  try {
    next = await route();
  } finally {
    if (next == null) _openDetail.remove(key);
  }
  if (next == null) return null;
  if (!context.mounted) {
    _openDetail.remove(key);
    return null;
  }
  _openDetail[key] = next;
  try {
    return await detailNavigator(context).push(next);
  } finally {
    if (identical(_openDetail[key], next)) _openDetail.remove(key);
    if (next case final TransitionRoute<T> page when page.navigator != null) {
      detailPagesLeaving.value = {...detailPagesLeaving.value, page};
      unawaited(
        page.completed.whenComplete(
          () =>
              detailPagesLeaving.value = {...detailPagesLeaving.value}
                ..remove(page),
        ),
      );
    }
  }
}

final _shellNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'shell');
final _browseNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'browse');

abstract class Routes {
  static const library = '/library/:categoryId';
  static const libraryDuplicates = '/library-duplicates';

  static const updates = '/updates';

  static const upcoming = '/upcoming';

  static const downloads = '/downloads';

  static const history = 'history';

  /// Downloads under More, which keeps back to More.
  static const moreDownloads = 'downloads';

  static const extensionRoute = '/extension';
  static const migrate = '/migrate';
  static const source = '/source';
  static const sourceFilter = '/source-filter';
  static const sourceManga = ':sourceId';
  static const sourceMangaType = '$sourceManga/:sourceType';
  static const sourcePreference = '$sourceManga/preference';

  static const more = '/more';
  static const settings = 'settings';
  static const librarySettings = 'library';
  static const editCategories = 'edit-categories';
  static const browseSettings = 'browse';
  static const extensionStoreSettings = 'extension-store';
  static const readerSettings = 'reader';
  static const appearanceSettings = 'appearance';
  static const generalSettings = 'general';
  static const backup = 'backup';
  static const serverSettings = 'server';
  static const serverNetwork = 'network';
  static const serverWebInterface = 'web-interface';
  static const serverOpds = 'opds';
  static const serverImages = 'images';
  static const serverDatabase = 'database';
  static const serverSignIn = 'sign-in';
  static const serverLogs = 'logs';
  static const syncSettings = 'sync';
  static const advancedSettings = 'advanced';
  static const imageProcessing = 'image-processing';
  static const downloadsSettings = 'downloads';
  static const offlineSettings = 'offline';
  static const notificationsSettings = 'notifications';
  static const connection = 'connection';
  static const account = 'account';
  static const trackingSettings = 'tracking';
  static const syncyomiSettings = 'syncyomi';
  static const koreaderSyncSettings = 'koreader-sync';
  static const hotkeysSettings = 'hotkeys';

  static const mangaRoute = '/manga/:mangaId';
  static const reader = 'chapter/:chapterId';
  static const libraryUpdateErrors = "/library-update-errors";
  static const about = 'about';
  static const globalSearch = '/global-search';
  static const globalSearchSource = 'source/:sourceId';

  /// A series' extension, opened from the series page.
  static const seriesSource = '/series-source/:sourceId';
  static const recommends = '/recommends/:mangaId';
  static const recommendsBrowse = '/recommends/:mangaId/:providerName';
  static const local = '/local';
  static const onboarding = '/onboarding';

  static const migrationGlobalSearch = '/migration/global-search';
  static const migrationBulkConfig = '/migration/bulk-config';
  static const migrationBulkRun = '/migration/bulk-run';
  static const migrationSourcePicker = '/migration/source-picker';
  static const migrationSourceManga = '/migration/source-manga';
}

/// Identity changes replace the container; keep the next initial location outside it.
String? _pendingRouteAfterIdentityChange;

void routeAfterIdentityChange(String location) {
  _pendingRouteAfterIdentityChange = location;
}

/// Server screens iOS opens while sync is on: settings, downloads, backups,
/// accounts and tracker logins run on the server (design 3.10). Each is a detail page;
/// the Server collection's tab screens stay closed.
bool isSyncServerToolLocation(String location) => const [
  '/more/settings/server',
  '/more/settings/backup',
  '/more/settings/downloads',
  '/more/settings/tracking',
  '/more/account',
].any((prefix) => location == prefix || location.startsWith('$prefix/'));

const localAppearanceLocation = '/local-appearance';

const localReaderSettingsLocation = '/local-reader-settings';

/// A settings page Local mode opens by its own path. It sits in the detail
/// shell like its Server mode route, so a wide screen keeps its tabs or
/// sidebar and the top bar that carries the page's title and back button.
GoRoute localSettingsRoute(String path, Widget screen) => GoRoute(
  path: path,
  pageBuilder: (context, state) => detailNavigationPage(context, state, screen),
);

String localCollectionLocation([String? section, int? request]) => Uri(
  path: Routes.local,
  queryParameters: section == null
      ? null
      : {'section': section, if (request != null) 'open': '$request'},
).toString();

Future<void> openLocalCollection(
  BuildContext context,
  WidgetRef ref, [
  String? section,
]) async {
  ref.read(onboardingCompleteProvider.notifier).update(true);
  if (context.mounted) context.go(localCollectionLocation(section));
}

/// Where iOS and iPad go instead of [location], or null to stay.
@visibleForTesting
String? localCollectionRedirect(
  String location, {
  required bool onboardingComplete,
  required bool serverScreens,
}) {
  final atOnboarding = location == const OnboardingRoute().location;
  if (!onboardingComplete) {
    return atOnboarding ? null : const OnboardingRoute().location;
  }
  // Both modes share one More, so its Appearance and Reader pages stay open
  // while a server is connected; only a /local link moves to the server's
  // own Library (Kuchie 2.1).
  if (atOnboarding || (serverScreens && location == Routes.local)) {
    return const LibraryRoute(categoryId: 0).location;
  }
  return null;
}

String serverCollectionLocation(String? section) => switch (section) {
  'updates' => const UpdatesRoute().location,
  'history' => const HistoryTabRoute().location,
  'browse' => const BrowseSourceRoute().location,
  'more' => const MoreRoute().location,
  'downloads' => const DownloadsRoute().location,
  _ => const LibraryRoute(categoryId: 0).location,
};

@riverpod
GoRouter routerConfig(Ref ref) {
  final shellState = ref.read(navigationShellStateProvider);
  ref.onDispose(() => shellState.shell = null);
  final router = GoRouter(
    routes: [
      ...$appRoutes,
      if (supportsLocalCollection) ...[
        // Local mode shows the same screens as Server mode; /local (and its
        // Live Activity links) lead to the matching tab.
        GoRoute(
          path: Routes.local,
          redirect: (context, state) =>
              switch (state.uri.queryParameters['section']) {
                'downloads' => const DownloadsRoute().location,
                final section => serverCollectionLocation(section),
              },
        ),
        localSettingsRoute(localAppearanceLocation, const AppearanceScreen()),
        localSettingsRoute(
          localReaderSettingsLocation,
          const ReaderSettingsScreen(),
        ),
      ],
    ],
    debugLogDiagnostics: kDebugMode,
    initialLocation: serverCollectionLocation(
      ref.read(startTabProvider.notifier).opening.name,
    ),
    navigatorKey: rootNavigatorKey,
    redirect: (context, state) {
      final complete = ref.read(onboardingCompleteProvider) ?? false;
      final atOnboarding =
          state.matchedLocation == const OnboardingRoute().location;
      if (supportsLocalCollection) {
        return localCollectionRedirect(
          state.matchedLocation,
          onboardingComplete: complete,
          serverScreens: ref.read(serverCollectionRuntimeEnabledProvider),
        );
      }
      if (!complete && !atOnboarding) return const OnboardingRoute().location;
      if (complete && atOnboarding) {
        return const LibraryRoute(categoryId: 0).location;
      }
      final pending = _pendingRouteAfterIdentityChange;
      if (pending != null) {
        _pendingRouteAfterIdentityChange = null;
        if (state.matchedLocation != pending) return pending;
      }
      // Redirect /more only when the desktop sidebar shows its Settings foot.
      if (state.matchedLocation == const MoreRoute().location &&
          context.usesDesktopShell &&
          context.windowSizeClass >= WindowSizeClass.expanded) {
        return const LibraryRoute(categoryId: 0).location;
      }
      return null;
    },
  );
  ref.onDispose(router.dispose);
  return router;
}

@TypedShellRoute<QuickSearchRoute>(
  routes: [
    TypedStatefulShellRoute<NavigationShellRoute>(
      branches: [
        TypedStatefulShellBranch<LibraryBranch>(
          routes: [
            TypedGoRoute<LibraryRoute>(path: Routes.library, routes: []),
          ],
        ),
        TypedStatefulShellBranch<UpdatesBranch>(
          routes: [TypedGoRoute<UpdatesRoute>(path: Routes.updates)],
        ),
        TypedStatefulShellBranch<HistoryBranch>(
          routes: [TypedGoRoute<HistoryTabRoute>(path: '/history')],
        ),
        TypedStatefulShellBranch<BrowserBranch>(
          routes: [
            TypedStatefulShellRoute<BrowseShellRoute>(
              branches: [
                TypedStatefulShellBranch<BrowseSourceBranch>(
                  routes: [
                    TypedGoRoute<BrowseSourceRoute>(
                      path: Routes.source,
                      routes: [
                        TypedGoRoute<SourcePreferenceRoute>(
                          path: Routes.sourcePreference,
                        ),
                        TypedGoRoute<SourceTypeRoute>(
                          path: Routes.sourceMangaType,
                        ),
                      ],
                    ),
                  ],
                ),
                TypedStatefulShellBranch<BrowseExtensionBranch>(
                  routes: [
                    TypedGoRoute<BrowseExtensionRoute>(
                      path: Routes.extensionRoute,
                      routes: [
                        TypedGoRoute<ExtensionInfoRoute>(path: ':pkgName'),
                      ],
                    ),
                  ],
                ),
                TypedStatefulShellBranch<BrowseMigrateBranch>(
                  routes: [
                    TypedGoRoute<BrowseMigrateRoute>(path: Routes.migrate),
                  ],
                ),
              ],
            ),
          ],
        ),
        TypedStatefulShellBranch<DownloadsBranch>(
          routes: [TypedGoRoute<DownloadsRoute>(path: Routes.downloads)],
        ),
        TypedStatefulShellBranch<MoreBranch>(
          routes: [
            TypedGoRoute<MoreRoute>(
              path: Routes.more,
              routes: [
                TypedGoRoute<HistoryRoute>(path: Routes.history),
                TypedGoRoute<MoreDownloadsRoute>(path: Routes.moreDownloads),
                TypedShellRoute<SettingsWindowShellRoute>(
                  routes: [
                    TypedGoRoute<AboutRoute>(path: Routes.about),
                    TypedGoRoute<ConnectionRoute>(path: Routes.connection),
                    TypedGoRoute<AccountRoute>(
                      path: Routes.account,
                      routes: [
                        TypedGoRoute<ManageUsersRoute>(
                          path: 'users',
                          routes: [
                            TypedGoRoute<AccountCodesRoute>(path: 'codes'),
                          ],
                        ),
                      ],
                    ),
                    TypedGoRoute<SettingsRoute>(
                      path: Routes.settings,
                      routes: [
                        TypedGoRoute<LibrarySettingsRoute>(
                          path: Routes.librarySettings,
                          routes: [
                            TypedGoRoute<EditCategoriesRoute>(
                              path: Routes.editCategories,
                            ),
                            TypedGoRoute<SettingsLibraryDuplicatesRoute>(
                              path: 'duplicates',
                            ),
                          ],
                        ),
                        TypedGoRoute<ServerSettingsRoute>(
                          path: Routes.serverSettings,
                          routes: [
                            TypedGoRoute<ImageProcessingRoute>(
                              path: Routes.imageProcessing,
                            ),
                            TypedGoRoute<ServerSignInRoute>(
                              path: Routes.serverSignIn,
                            ),
                            TypedGoRoute<ServerNetworkRoute>(
                              path: Routes.serverNetwork,
                            ),
                            TypedGoRoute<ServerWebInterfaceRoute>(
                              path: Routes.serverWebInterface,
                            ),
                            TypedGoRoute<ServerOpdsRoute>(
                              path: Routes.serverOpds,
                            ),
                            TypedGoRoute<ServerImagesRoute>(
                              path: Routes.serverImages,
                            ),
                            TypedGoRoute<ServerDatabaseRoute>(
                              path: Routes.serverDatabase,
                            ),
                            TypedGoRoute<ServerLogsRoute>(
                              path: Routes.serverLogs,
                            ),
                          ],
                        ),
                        TypedGoRoute<SyncRoute>(path: Routes.syncSettings),
                        TypedGoRoute<AdvancedRoute>(
                          path: Routes.advancedSettings,
                        ),
                        TypedGoRoute<ReaderSettingsRoute>(
                          path: Routes.readerSettings,
                        ),
                        TypedGoRoute<AppearanceSettingsRoute>(
                          path: Routes.appearanceSettings,
                        ),
                        TypedGoRoute<GeneralSettingsRoute>(
                          path: Routes.generalSettings,
                        ),
                        TypedGoRoute<BrowseSettingsRoute>(
                          path: Routes.browseSettings,
                          routes: [
                            TypedGoRoute<ExtensionStoreRoute>(
                              path: Routes.extensionStoreSettings,
                            ),
                          ],
                        ),
                        TypedGoRoute<BackupRoute>(path: Routes.backup),
                        TypedGoRoute<DownloadsSettingsRoute>(
                          path: Routes.downloadsSettings,
                        ),
                        TypedGoRoute<OfflineSettingsRoute>(
                          path: Routes.offlineSettings,
                        ),
                        TypedGoRoute<NotificationsSettingsRoute>(
                          path: Routes.notificationsSettings,
                        ),
                        TypedGoRoute<TrackingSettingsRoute>(
                          path: Routes.trackingSettings,
                        ),
                        TypedGoRoute<SyncYomiSettingsRoute>(
                          path: Routes.syncyomiSettings,
                        ),
                        TypedGoRoute<KoreaderSyncSettingsRoute>(
                          path: Routes.koreaderSyncSettings,
                        ),
                        TypedGoRoute<HotkeysSettingsRoute>(
                          path: Routes.hotkeysSettings,
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ],
    ),
    TypedShellRoute<DetailNavigationShellRoute>(
      routes: [
        TypedGoRoute<MangaRoute>(
          path: Routes.mangaRoute,
          routes: [TypedGoRoute<ReaderRoute>(path: Routes.reader)],
        ),
        TypedGoRoute<LibraryUpdateErrorsRoute>(
          path: Routes.libraryUpdateErrors,
        ),
        TypedGoRoute<UpcomingRoute>(path: Routes.upcoming),
        TypedGoRoute<SeriesSourceRoute>(path: Routes.seriesSource),
        TypedGoRoute<GlobalSearchRoute>(
          path: Routes.globalSearch,
          routes: [
            TypedGoRoute<GlobalSearchSourceRoute>(
              path: Routes.globalSearchSource,
            ),
          ],
        ),
        TypedGoRoute<LibraryDuplicatesRoute>(path: Routes.libraryDuplicates),
        TypedGoRoute<RecommendsRoute>(path: Routes.recommends),
        TypedGoRoute<RecommendsBrowseRoute>(path: Routes.recommendsBrowse),
        TypedGoRoute<SourceFilterRoute>(path: Routes.sourceFilter),
        TypedGoRoute<MigrationGlobalSearchRoute>(
          path: Routes.migrationGlobalSearch,
        ),
        TypedGoRoute<MigrationBulkConfigRoute>(
          path: Routes.migrationBulkConfig,
        ),
        TypedGoRoute<MigrationBulkRunRoute>(path: Routes.migrationBulkRun),
        TypedGoRoute<MigrationSourcePickerRoute>(
          path: Routes.migrationSourcePicker,
        ),
        TypedGoRoute<MigrationSourceMangaRoute>(
          path: Routes.migrationSourceManga,
        ),
      ],
    ),
  ],
)
@immutable
class QuickSearchRoute extends ShellRouteData {
  const QuickSearchRoute();

  static final $navigatorKey = _quickOpenNavigatorKey;

  @override
  Widget builder(context, state, navigator) =>
      AnnotatedRegion<SystemUiOverlayStyle>(
        // Pages without an AppBar, as on iPad, take the status bar from here.
        value: isAndroidRuntime
            ? androidSystemBars(Theme.of(context).brightness)
            : (Theme.of(context).appBarTheme.systemOverlayStyle ??
                      const SystemUiOverlayStyle())
                  .copyWith(
                    systemNavigationBarColor: Theme.of(
                      context,
                    ).colorScheme.surface.withValues(alpha: 0.60),
                  ),
        child: GlobalShortcutHost(child: SearchStackScreen(child: navigator)),
      );

  @override
  Page<void> pageBuilder(context, state, navigator) =>
      navigationShellPage(context, state, builder(context, state, navigator));
}

class NavigationShellRoute extends StatefulShellRouteData {
  const NavigationShellRoute();

  static final $navigatorKey = _shellNavigatorKey;

  @override
  Widget builder(context, state, navigationShell) => Consumer(
    builder: (context, ref, _) {
      ref.read(navigationShellStateProvider).shell = navigationShell;
      final shell = ImportedFilesHost(
        key: ValueKey(ref.watch(localLibraryActiveProvider)),
        child: NavigationShellScreen(child: navigationShell),
      );
      // Local mode: this iPhone's catalog behind the same screens.
      return ref.watch(localLibraryActiveProvider)
          ? LocalModeHost(child: shell)
          : shell;
    },
  );

  @override
  Page<void> pageBuilder(context, state, navigationShell) =>
      navigationShellPage(
        context,
        state,
        builder(context, state, navigationShell),
      );
}

final navigationShellStateProvider = Provider((ref) => NavigationShellState());

class NavigationShellState {
  StatefulNavigationShell? shell;
}

class DetailNavigationShellRoute extends ShellRouteData {
  const DetailNavigationShellRoute();

  @override
  Widget builder(context, state, navigator) =>
      DetailNavigationShellScreen(framed: false, child: navigator);

  @override
  Page<void> pageBuilder(context, state, navigator) =>
      detailNavigationShellPage(context, state, navigator);
}
