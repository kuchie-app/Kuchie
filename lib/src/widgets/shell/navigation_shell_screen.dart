// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pub_semver/pub_semver.dart';

import '../../constants/app_constants.dart';
import '../../constants/app_distribution.dart';
import '../../features/about/data/about_repository.dart';
import '../../features/about/data/web_update_browser.dart';
import '../../features/about/presentation/about/widget/app_update_dialog.dart';
import '../../features/about/presentation/about/widget/update_alert_checker.dart';
import '../../features/account/data/account_providers.dart';
import '../../features/auth/presentation/basic_auth_deprecation.dart';
import '../../features/browse_center/presentation/browse/browse_reopened.dart';
import '../../features/local_collection/data/local_library_bridge.dart';
import '../../features/offline/data/account_storage_recovery_state.dart';
import '../../features/offline/presentation/account_storage_recovery_banner.dart';
import '../../features/settings/presentation/incognito/incognito_mode.dart';
import '../../global_providers/package_info.dart';
import '../../graphql/__generated__/schema.graphql.dart';
import '../../routes/router_config.dart';
import '../../utils/extensions/custom_extensions.dart';
import '../../utils/misc/toast/toast.dart';
import '../../utils/motion/motion_tier.dart';
import '../../utils/motion/rise_in.dart';
import '../desktop/desktop_page_frame.dart';
import '../desktop/desktop_top_bar.dart';
import '../emoticons.dart';
import '../ios/apple_glass_capability.dart';
import '../ios/side_bar.dart';
import '../selection_action_bar.dart';
import 'big_screen_navigation_bar.dart';
import 'incognito_banner.dart';
import 'nav_tabs_preference.dart';
import 'small_screen_navigation_bar.dart';
import 'tab_bar_shrink.dart';
import 'top_tabs.dart';
import 'update_progress_banner.dart';

class NavigationShellScreen extends HookConsumerWidget {
  const NavigationShellScreen({super.key, required this.child});
  final StatefulNavigationShell child;

  Future<void> checkForUpdate({
    required String? title,
    required BuildContext context,
    required WidgetRef ref,
    required Future<AsyncValue<Version?>> Function() updateCallback,
    required Toast? toast,
  }) async {
    final AsyncValue<Version?> versionResult = await updateCallback();
    toast?.close();
    if (!context.mounted) return;
    versionResult.whenOrNull(
      data: (version) {
        if (version == null) return;
        final dismissed = ref.read(dismissedUpdateVersionProvider);
        if (dismissed != null && dismissed.isNotEmpty) {
          Version? skipped;
          try {
            skipped = Version.parse(dismissed);
          } catch (_) {
            skipped = null;
          }
          if (skipped != null && version.compareTo(skipped) <= 0) return;
        }
        appUpdateDialog(
          title: title ?? kAppName,
          newRelease: "v${version.canonicalizedVersion}",
          context: context,
          toast: toast,
          onSkipChanged: (skip) => ref
              .read(dismissedUpdateVersionProvider.notifier)
              .update(skip ? version.canonicalizedVersion : ''),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final serverHosted = ref.watch(serverHostedWebProvider);
    final canManage = ref
        .watch(settledAccountAccessProvider)
        .allows(Enum$UserPermission.MANAGE_SETTINGS);
    final local = ref.watch(localLibraryActiveProvider);
    useEffect(() {
      // The server's own update reminders; Local mode has no server.
      if (local) return null;
      final checker = UpdateAlertChecker(
        context,
        ProviderScope.containerOf(context, listen: false),
      );
      Future.microtask(checker.start);
      return checker.dispose;
    }, [serverHosted, canManage, local]);
    useEffect(() {
      if (!serverHosted) {
        if (!supportsClientReleaseChecks) return null;
        Future.microtask(() async {
          if (!context.mounted) return;
          await ref.read(startupWebRevisionProvider.future);
          if (!context.mounted || ref.read(serverHostedWebProvider)) return;
          await checkForUpdate(
            title: ref.read(packageInfoProvider).appName,
            context: context,
            ref: ref,
            updateCallback: ref.read(aboutRepositoryProvider).checkUpdate,
            toast: ref.read(toastProvider),
          );
        });
        return null;
      }

      // Widget subscriptions pause when About or Settings covers this shell.
      final container = ProviderScope.containerOf(context, listen: false);
      final messenger = ScaffoldMessenger.of(context);
      ScaffoldFeatureController<MaterialBanner, MaterialBannerClosedReason>?
      banner;
      bool active = true;
      final reloadSubscription = container.listen(
        webBuildReloadRequiredProvider,
        (previous, required) {
          if (!required || banner != null) return;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (active && context.mounted && banner == null) {
              banner = messenger.showMaterialBanner(
                webBuildReloadBanner(context),
              );
            }
          });
          WidgetsBinding.instance.ensureVisualUpdate();
        },
        fireImmediately: true,
      );
      void checkInstalledBuild() {
        container.read(webBuildReloadRequiredProvider.notifier).check();
      }

      checkInstalledBuild();
      final removeListeners = listenForWebUpdate(checkInstalledBuild);
      return () {
        active = false;
        removeListeners();
        reloadSubscription.close();
        if (messenger.mounted) banner?.close();
      };
    }, [serverHosted]);
    useEffect(() {
      Future.microtask(() {
        if (context.mounted) {
          maybeShowBasicAuthDeprecation(context: context, ref: ref);
        }
      });
      return null;
    }, const []);

    useEffect(() {
      // For Default tab › Last opened tab.
      final tab = AppTab.values.firstWhere(
        (tab) => tab.branch == child.currentIndex,
      );
      ref.read(startTabProvider.notifier).remember(tab);
      return null;
    }, [child.currentIndex]);

    final compact = context.windowSizeClass < WindowSizeClass.medium;
    // A selection bar on screen hides the phone's tab bar until it goes.
    final selecting = useValueListenable(selectionBarsShown) > 0;
    final glass = supportsAppleGlass(context);
    final smallTabBar = useValueNotifier(false);
    final recoveryShown = ref.watch(accountStorageRecoveryProvider) != null;
    // Phones with glass show the incognito banner on top (wide screens keep it
    // at the bottom of the page).
    final incognitoOnTop =
        compact && glass && !recoveryShown && ref.watch(incognitoModeProvider);
    // Phones follow Settings › Customize tabs; wide screens show every
    // branch in its route order.
    final navTabs = ref.watch(navTabsProvider);
    final phoneTabs = navTabs.visible;
    final branchOrder = compact
        ? [for (final tab in phoneTabs) tab.branch]
        : const [0, 1, 2, 3, 4, 5];
    // Downloads opens from More on the Liquid Glass tab bar.
    final branchSelection = branchOrder.indexOf(child.currentIndex);
    final tabSelection = branchSelection < 0
        ? branchOrder.length - 1
        : branchSelection;

    // goBranch builds no back stack; Back from a non-home root must select Library.
    const homeBranch = 0;
    void switchTo(int navBarIndex) {
      final target = branchOrder[navBarIndex];
      // Browse opens on Sources, not the Extensions or Migrate tab left open.
      if (target == AppTab.browse.branch && target != child.currentIndex) {
        browseReopened.value++;
        const BrowseSourceRoute().go(context);
        return;
      }
      child.goBranch(target, initialLocation: target == child.currentIndex);
    }

    // Use body context after Scaffold consumes keyboard insets; a banner on
    // top (recovery, or incognito with glass) already reserves the status bar
    // and the Dynamic Island.
    final page = recoveryShown || incognitoOnTop
        ? Builder(
            builder: (context) => MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: child,
            ),
          )
        : child;
    // An iPhone Duo has its tabs beside the page, in line with its camera.
    final side = SideBar.maybeOf(context) != null;
    // A phone on its side has no height for a bar at the bottom as well.
    final tabsOnTop = !side && context.isLandscapePhone;
    final tabs = [
      for (final tab in phoneTabs) navTabData(tab, labels: navTabs.labels),
    ];
    final content = TopTabsScope(
      tabs: tabsOnTop
          ? TopTabs(
              tabs: tabs,
              selectedIndex: tabSelection,
              onSelected: switchTo,
            )
          : null,
      child: UpdatePillOverlay(child: EmoticonsPageArea(child: page)),
    );

    final Widget scaffold;
    if (context.windowSizeClass >= WindowSizeClass.medium) {
      scaffold = Material(
        color: Theme.of(context).scaffoldBackgroundColor,
        // Without a bottom bar, protect rail/content from system navigation controls and cutouts.
        child: SideFrame(
          tabs: SideTabs.wide(
            selectedBranch: child.currentIndex,
            onSelected: (branch) => switchTo(branchOrder.indexOf(branch)),
          ),
          child: SafeArea(
            child: Column(
              children: [
                if (context.usesTopTabBar && !side)
                  WideTopTabs(
                    selectedBranch: child.currentIndex,
                    onSelected: (branch) =>
                        switchTo(branchOrder.indexOf(branch)),
                  ),
                if (showsMergedTopBar(context)) const DesktopTopBar(),
                // Move the keyed body across breakpoints without remounting scroll, focus or drafts.
                Expanded(
                  key: const ValueKey('shellBody'),
                  child: Row(
                    children: [
                      if (!context.usesTopTabBar)
                        BigScreenNavigationBar(
                          selectedIndex: child.currentIndex,
                          onDestinationSelected: switchTo,
                        ),
                      // Root Scaffold for banners and snackbars: right of the rail, below the top bar.
                      Expanded(
                        child: Scaffold(
                          body: Column(
                            children: [
                              const AccountStorageRecoveryBanner(
                                insetTop: true,
                              ),
                              Expanded(
                                child: DesktopPageFrame(
                                  wrapsNavigator: true,
                                  child: content,
                                ),
                              ),
                              const IncognitoBanner(),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } else {
      scaffold = Scaffold(
        extendBody: glass,
        // The sensor housing is beside the page when the phone is on its side.
        body: SideFrame(
          tabs: SideTabs(
            tabs: phoneTabs,
            selectedIndex: tabSelection,
            onSelected: switchTo,
            visible: !selecting,
          ),
          child: SafeArea(
            top: false,
            bottom: false,
            child: Column(
              children: [
                const AccountStorageRecoveryBanner(insetTop: true),
                if (glass) IncognitoBanner(insetTop: !recoveryShown),
                Expanded(
                  child: glass && !tabsOnTop && !side
                      ? AppleGlassDockScope(
                          height: NavigationBarTheme.of(context).height ?? 80,
                          child: TabBarShrink(
                            small: smallTabBar,
                            enabled:
                                !selecting &&
                                context.motionTier != MotionTier.off &&
                                !MediaQuery.accessibleNavigationOf(context),
                            page: GoRouterState.of(context).uri,
                            child: content,
                          ),
                        )
                      : content,
                ),
                if (!glass) const IncognitoBanner(),
              ],
            ),
          ),
        ),
        floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
        bottomNavigationBar: tabsOnTop || side
            ? null
            // Without glass the bar sat above the home indicator; keep that
            // room so the selection bar does not drop under it.
            : selecting && !glass
            ? SizedBox(height: MediaQuery.paddingOf(context).bottom)
            // With glass it is only not shown: the lists keep their room, and
            // the native bar comes back without being made again.
            : RiseIn(
                shown: !selecting,
                atFirst: false,
                child: Visibility(
                  visible: !selecting,
                  maintainState: true,
                  maintainAnimation: true,
                  maintainSize: true,
                  child: SmallScreenNavigationBar(
                    selectedIndex: tabSelection,
                    glassLayout: glass,
                    tabs: tabs,
                    small: smallTabBar,
                    onDestinationSelected: (index) {
                      smallTabBar.value = false;
                      switchTo(index);
                    },
                  ),
                ),
              ),
      );
    }

    // go_router 14.x skips shell PopScope at branch roots; intercept the manifest-enabled legacy Back path.
    return BackButtonListener(
      onBackButtonPressed: () async {
        final router = GoRouter.of(context);
        if (child.currentIndex == homeBranch || router.canPop()) return false;
        // The tab's own page comes first: it may have a selection or a search
        // to close.
        if (!await router.routerDelegate.popRoute()) {
          child.goBranch(homeBranch);
        }
        return true; // handled — do not exit
      },
      child: scaffold,
    );
  }
}
