// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'constants/app_constants.dart';
import 'constants/app_sizes.dart';
import 'constants/app_theme.dart';
import 'features/auth/data/auth_state.dart';
import 'features/auth/presentation/sign_in_again.dart';
import 'features/local_collection/data/local_collection_platform.dart';
import 'features/local_collection/data/local_download_lifecycle.dart';
import 'features/notifications/controller/notifications_controller.dart';
import 'features/notifications/data/background/notification_worker.dart';
import 'features/notifications/data/local_notification_service.dart';
import 'features/offline/data/download_live_activity.dart';
import 'features/reading_widget/reading_widget_host.dart';
import 'features/security/app_security.dart';
import 'features/settings/presentation/appearance/widgets/app_theme_selector/app_theme_providers.dart';
import 'features/settings/presentation/appearance/widgets/is_true_black/is_true_black_tile.dart';
import 'features/settings/presentation/appearance/widgets/liquid_glass/liquid_glass_tile.dart';
import 'features/settings/presentation/appearance/widgets/refresh_rate/highest_refresh_rate_tile.dart';
import 'features/settings/presentation/general/widgets/force_portrait_tile.dart';
import 'features/settings/presentation/incognito/incognito_mode.dart';
import 'features/settings/widgets/app_theme_mode_tile/app_theme_mode_tile.dart';
import 'features/sync/controller/server_mode.dart';
import 'features/sync/controller/sync_scheduler.dart';
import 'global_providers/global_providers.dart';
import 'l10n/generated/app_localizations.dart';
import 'routes/mode_pages.dart';
import 'routes/router_config.dart';
import 'utils/date_format/app_date_format.dart';
import 'utils/extensions/custom_extensions.dart';
import 'utils/launch_url_in_web.dart';
import 'utils/misc/toast/toast.dart';
import 'utils/motion/reduce_motion.dart';
import 'utils/network/timeout_http_client.dart';
import 'utils/platform/quick_scroll_start.dart';
import 'utils/platform/refresh_rate.dart';
import 'utils/theme/app_theme_builder.dart';
import 'utils/theme/material_you.dart';
import 'widgets/desktop/desktop_page_frame.dart';
import 'widgets/desktop/desktop_window_scaffold.dart';
import 'widgets/ios/apple_glass_capability.dart';
import 'widgets/ios/apple_glass_toolbar.dart';
import 'widgets/ios/side_bar.dart';
import 'widgets/kuchie_character_motion.dart';
import 'widgets/web_page_title.dart';

class KuchieApp extends HookConsumerWidget {
  const KuchieApp({
    super.key,
    required this.glassCapability,
    this.sessionChanging = false,
  });

  final AppleGlassCapability glassCapability;
  final bool sessionChanging;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appleGlass = effectiveAppleGlass(
      capability: glassCapability,
      saved: ref.watch(liquidGlassPreferenceProvider),
    );
    final routes = ref.watch(routerConfigProvider);
    final serverEnabled = ref.watch(serverCollectionRuntimeEnabledProvider);
    // A phone keeps its screens through a sign-in, and the page or sheet it
    // started on shows that it works. Elsewhere the app starts anew.
    final covered = sessionChanging && !supportsLocalCollection;

    // Asked first, before anything that comes back talks to the network.
    useEffect(() {
      final lifecycle = AppLifecycleListener(onShow: TimeoutHttpClient.appWoke);
      return lifecycle.dispose;
    }, const []);

    // iOS (Kuchie 2.1): a connected server that answers shows its own
    // screens; away from home, or with sync off, the Local library.
    useEffect(() {
      if (!supportsLocalCollection) return null;
      ref.read(serverAwayWatcherProvider).start();
      // Sync runs whichever screens show: the server's or the Local ones.
      // Connecting a server makes a new scheduler, so each one is started;
      // before, sync ran no more until Kuchie was opened again.
      final scheduler = ref.listenManual(
        syncServiceProvider,
        (_, next) => scheduleMicrotask(next.start),
        fireImmediately: true,
      );
      return scheduler.close;
    }, const []);
    final mode = ref.watch(serverModeProvider.notifier);
    final pages = ref.watch(modePagesProvider);
    useEffect(() {
      if (!supportsLocalCollection) return null;
      mode.holdsReturn = () => pages.holdsReturn;
      return () => mode.holdsReturn = null;
    }, [mode, pages]);
    ref.listen<bool>(serverCollectionRuntimeEnabledProvider, (previous, next) {
      if (!supportsLocalCollection || previous == next) return;
      unawaited(pages.switched(toServer: next));
    });

    // Initialization also drains a cold-start notification tap; Android settings are required.
    useEffect(() {
      if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
        return null;
      }
      bool allowed(NotificationPayload payload) =>
          context.mounted &&
          (!payload.requiresSession ||
              ref
                  .read(notificationsControllerProvider)
                  .acceptsNotification(payload));

      void go(NotificationPayload p) {
        if (!allowed(p)) return;
        if (p.isUpdateErrors) {
          routes.go(const LibraryUpdateErrorsRoute().location);
        } else if (p.mangaId != null && p.chapterId != null) {
          routes.go(
            ReaderRoute(mangaId: p.mangaId!, chapterId: p.chapterId!).location,
          );
        } else {
          routes.go(const UpdatesRoute().location);
        }
      }

      void onResponse(NotificationResponse r) {
        final action = r.actionId;
        if (action == kNotifActionMarkRead || action == kNotifActionDownload) {
          final payload = NotificationPayload.decode(r.payload);
          if (allowed(payload)) handleNotificationAction(action, r.payload);
          return;
        }
        final raw = r.payload;
        if (raw != null && raw.startsWith('url:')) {
          launchUrlInWeb(context, raw.substring(4), ref.read(toastProvider));
          return;
        }
        final p = NotificationPayload.decode(r.payload);
        if (!allowed(p)) return;
        if (action == kNotifActionView && p.mangaId != null) {
          routes.go(MangaRoute(mangaId: p.mangaId!).location);
        } else {
          go(p);
        }
      }

      final service = LocalNotificationService();
      service
          .init(onTap: onResponse, onBackgroundTap: notificationActionCallback)
          .then((_) async {
            final launch = await service.launchPayload();
            if (launch != null) go(launch);
          });
      return null;
    }, const []);

    final themeMode = ref.watch(appThemeModeProvider);
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(followThemeMode(themeMode ?? ThemeMode.system)),
      );
      return null;
    }, [themeMode]);
    final appLocale = ref.watch(l10nProvider);
    final appTheme = ref.watch(appThemeKeyProvider) ?? AppTheme.indigoNight;
    final customSeed = ref.watch(customThemeColorProvider);
    useValueListenable(wallpaperPalettes);
    useOnAppLifecycleStateChange((_, state) {
      if (state == AppLifecycleState.resumed) {
        unawaited(readWallpaperPalettes());
        unawaited(readAndroidRefreshRate());
      }
    });
    final isTrueBlack = effectiveTrueBlack(
      saved: ref.watch(isTrueBlackProvider),
      theme: appTheme,
      appleGlass: appleGlass,
    );
    applyForcePortrait(ref.watch(forcePortraitProvider).ifNull());
    unawaited(
      useHighestRefreshRate(ref.watch(highestRefreshRateProvider).ifNull()),
    );
    return MaterialApp.router(
      builder: (context, child) {
        final toastWrapped = FToastBuilder()(context, child);
        final glassBars =
            appleGlass && context.windowSizeClass == WindowSizeClass.compact;
        return SideBarHost(
          child: AppleGlassScope(
            available: appleGlass,
            capability: glassCapability,
            child: Theme(
              data: glassBars
                  ? appleGlassBarTheme(Theme.of(context))
                  : Theme.of(context),
              child: ScrollbarTheme(
                data: context.windowSizeClass >= WindowSizeClass.medium
                    ? wideScreenScrollbarTheme(Theme.of(context).colorScheme)
                    : const ScrollbarThemeData(),
                child: ReduceMotionScope(
                  child: AppDateFormatScope(
                    child: DesktopWindowScaffold(
                      child: AppSecurityGate(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            DownloadLiveActivityHost(
                              enabled: !sessionChanging,
                              serverEnabled: serverEnabled,
                            ),
                            const LocalDownloadLifecycleHost(),
                            ReadingWidgetHost(enabled: !sessionChanging),
                            Offstage(
                              offstage: covered,
                              child: TickerMode(
                                enabled: !covered,
                                child: SignInAgainHost(
                                  // Signed out, the server's screens are gone.
                                  enabled:
                                      serverEnabled ||
                                      ref.watch(needsReauthProvider),
                                  child: kIsWeb
                                      ? _WebTitleBridge(
                                          routes: routes,
                                          child: _IncognitoNotificationBridge(
                                            child: toastWrapped,
                                          ),
                                        )
                                      : _IncognitoNotificationBridge(
                                          child: toastWrapped,
                                        ),
                                ),
                              ),
                            ),
                            if (covered)
                              const Scaffold(
                                body: Center(
                                  child: CircularProgressIndicator(),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      title: kAppName,
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(
        theme: appTheme,
        brightness: Brightness.light,
        customSeed: Color(customSeed ?? 0xFF7C7BFF),
        amoled: false,
      ),
      darkTheme: buildAppTheme(
        theme: appTheme,
        brightness: Brightness.dark,
        customSeed: Color(customSeed ?? 0xFF7C7BFF),
        amoled: isTrueBlack,
      ),
      themeMode: themeMode ?? ThemeMode.system,
      scrollBehavior: const AppScrollBehavior(),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        // gen-l10n's list registers flutter/material's delegates, not material_ui's.
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: appLocale,
      routerConfig: routes,
    );
  }
}

class AccountSessionLoading extends ConsumerWidget {
  const AccountSessionLoading({
    super.key,
    this.glassCapability = AppleGlassCapability.unsupported,
  });

  final AppleGlassCapability glassCapability;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(appThemeModeProvider) ?? ThemeMode.system;
    final brightness = switch (mode) {
      ThemeMode.dark => Brightness.dark,
      ThemeMode.light => Brightness.light,
      ThemeMode.system => MediaQuery.platformBrightnessOf(context),
    };
    return Theme(
      data: buildAppTheme(
        theme: ref.watch(appThemeKeyProvider) ?? AppTheme.indigoNight,
        brightness: brightness,
        customSeed: Color(ref.watch(customThemeColorProvider) ?? 0xFF7C7BFF),
        // Matches the app theme so the loading screen does not flash a lighter shade.
        amoled: effectiveTrueBlack(
          saved: ref.watch(isTrueBlackProvider),
          theme: ref.watch(appThemeKeyProvider) ?? AppTheme.indigoNight,
          appleGlass: effectiveAppleGlass(
            capability: glassCapability,
            saved: ref.watch(liquidGlassPreferenceProvider),
          ),
        ),
      ),
      child: const Directionality(
        textDirection: TextDirection.ltr,
        child: Material(
          child: Center(
            child: KuchieCharacterMotion(phase: KuchieCharacterPhase.intro),
          ),
        ),
      ),
    );
  }
}

class _WebTitleBridge extends StatelessWidget {
  const _WebTitleBridge({required this.routes, required this.child});

  final GoRouter routes;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // Imperative pops update the delegate only; pushes also need the route-information provider.
    return ListenableBuilder(
      listenable: Listenable.merge([
        routes.routerDelegate,
        routes.routeInformationProvider,
      ]),
      builder: (context, _) =>
          WebPageTitle(uri: _titleUri(routes), child: child),
    );
  }
}

// Read imperative matches for pushed URIs; before the first route, only the provider URI is safe.
Uri _titleUri(GoRouter routes) {
  final configuration = routes.routerDelegate.currentConfiguration;
  if (configuration.isEmpty) {
    return routes.routeInformationProvider.value.uri;
  }
  RouteMatchBase route = configuration.matches.last;
  while (route is ShellRouteMatch && route.matches.isNotEmpty) {
    route = route.matches.last;
  }
  if (route is ImperativeRouteMatch) return route.matches.uri;
  return configuration.uri;
}

// Must be below MaterialApp because context.l10n is null above it.
class _IncognitoNotificationBridge extends ConsumerWidget {
  const _IncognitoNotificationBridge({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final incognitoTitle = context.l10n.notificationIncognitoTitle;
      final incognitoBody = context.l10n.notificationIncognitoBody;
      ref.listen<bool>(incognitoModeProvider, (_, on) async {
        final service = LocalNotificationService();
        await service.init();
        if (on) {
          await service.showIncognito(incognitoTitle, incognitoBody);
        } else {
          await service.cancelIncognito();
        }
      });
    }
    return child;
  }
}

/// Adds mouse and trackpad drag scrolling to the default wheel/touch behavior.
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      getPlatform(context) == TargetPlatform.iOS
      ? QuickStartScrollPhysics(parent: super.getScrollPhysics(context))
      : super.getScrollPhysics(context);

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    if (axisDirectionToAxis(details.direction) == Axis.horizontal) return child;
    final scrollable = context.widget;
    // Flutter omits physics from ScrollableDetails in the scrollbar builder.
    for (
      var physics =
          details.physics ??
          (scrollable is Scrollable ? scrollable.physics : null);
      physics != null;
      physics = physics.parent
    ) {
      if (!physics.allowUserScrolling) return child;
    }
    if (context.windowSizeClass == WindowSizeClass.compact) {
      return super.buildScrollbar(context, child, details);
    }
    return Scrollbar(
      controller: details.controller,
      child: desktopScrollReservesGutter(context)
          ? Padding(
              padding: const EdgeInsetsDirectional.only(
                end: kDesktopScrollbarGutter,
              ),
              child: child,
            )
          : child,
    );
  }

  @override
  Set<PointerDeviceKind> get dragDevices => const {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
    PointerDeviceKind.unknown,
  };
}
