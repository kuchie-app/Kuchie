// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:io' show Platform;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../constants/db_keys.dart';
import '../../../constants/enum.dart';
import '../../../constants/urls.dart';
import '../../../global_providers/global_providers.dart';
import '../../../routes/navigation.dart';
import '../../../routes/router_config.dart';
import '../../../utils/extensions/custom_extensions.dart';
import '../../../utils/launch_url_in_web.dart';
import '../../../utils/misc/toast/toast.dart';
import '../../../utils/motion/reduce_motion.dart';
import '../../../utils/network/graphql_errors.dart';
import '../../../utils/platform/web_auth_mode.dart';
import '../../../utils/theme/brand.dart';
import '../../../widgets/app_bottom_sheet.dart';
import '../../../widgets/ios/apple_glass_dropdown.dart';
import '../../../widgets/kuchie_character_motion.dart';
import '../../../widgets/kuchie_motion_reveal.dart';
import '../../../widgets/newest_switcher_layout.dart';
import '../../account/data/account_actions.dart';
import '../../account/data/account_providers.dart';
import '../../account/data/server_account_capability.dart';
import '../../account/domain/account_access.dart';
import '../../account/presentation/account_code_dialog.dart';
import '../../auth/data/auth_coordinator.dart';
import '../../auth/data/auth_credentials_store.dart';
import '../../auth/data/auth_recovery_target.dart';
import '../../auth/data/custom_headers_store.dart';
import '../../auth/data/ui_login_token_rejected.dart';
import '../../auth/presentation/sign_in_action.dart';
import '../../local_collection/data/local_collection_platform.dart';
import '../../local_collection/presentation/local_ui.dart';
import '../../security/security_settings_screen.dart';
import '../../settings/data/server_connection/server_port.dart';
import '../../settings/data/server_connection/server_url.dart';
import '../../settings/presentation/appearance/widgets/app_theme_selector/app_theme_selector.dart';
import '../../settings/presentation/connection/custom_headers_section.dart';
import '../../settings/widgets/app_theme_mode_tile/app_theme_mode_tile.dart';
import '../../settings/widgets/settings_group_card/settings_group_card.dart';
import '../data/onboarding_complete.dart';
import '../data/server_discovery.dart';
import '../data/server_resolver.dart';
import 'onboarding_motion.dart';
import 'onboarding_sign_in.dart';

/// How [ServerStep] keeps its drafts and finishes signing in, so Sync can
/// reuse the step without touching onboarding's state.
class ServerStepHost {
  const ServerStepHost({
    required this.prefix,
    required this.finishSignIn,
    required this.signedIn,
    this.stepLabel = true,
    this.intro,
    this.iosHeader,
  });

  static const onboarding = ServerStepHost(
    prefix: 'onboarding',
    finishSignIn: finishOnboardingSignIn,
    signedIn: _onboardingSignedIn,
  );

  /// SharedPreferences prefix for the address draft and a pending probe.
  final String prefix;

  /// Runs `signIn`, then records that the step is done.
  final Future<void> Function(WidgetRef ref, Future<void> Function() signIn)
  finishSignIn;

  /// Whether `finishSignIn` has completed.
  final bool Function(SharedPreferences preferences) signedIn;

  /// Shows onboarding's "Step 2 of 3"; a host with its own steps hides it.
  final bool stepLabel;

  /// A line under the title saying what connecting does.
  final String Function(BuildContext context)? intro;

  /// On iOS, draws the title and intro its own way (Sync: a card with a
  /// stage), and the step's fields and actions become iOS Settings groups.
  final Widget Function(BuildContext context, String title, String? intro)?
  iosHeader;
}

bool _onboardingSignedIn(SharedPreferences preferences) =>
    preferences.getInt('onboarding.step') == 2;

class OnboardingScreen extends HookConsumerWidget {
  const OnboardingScreen({super.key});

  static const _stepCount = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preferences = ref.watch(sharedPreferencesProvider);
    // iOS keeps the library here: Appearance, then All set. A Suwayomi
    // server joins later through More → Sync. Other platforms still set up
    // the Server collection.
    final localOnly = supportsLocalCollection;
    final resume =
        !localOnly &&
        ref.watch(onboardingCompleteProvider) != true &&
        preferences.getInt('onboarding.step') == 2;
    final targetSection = preferences.getString('onboarding.returnSection');
    final savedStep = preferences.getInt('onboarding.step') ?? 0;
    final step = useState(
      localOnly
          ? 0
          : resume
          ? 2
          : savedStep.clamp(0, 1),
    );
    final nextRequest = useState(0);
    final activity = useState<String?>(null);
    // Local skips the server step but still lands on the All set screen.
    final localFinish = useState(false);
    final changingMode = useRef(false);
    useEffect(() {
      if (resume) {
        Future.microtask(() {
          if (!context.mounted) return;
          step.value = 2;
        });
      }
      return null;
    }, [resume]);

    Future<void> moveTo(int next) async {
      nextRequest.value = 0;
      await preferences.setInt('onboarding.step', next.clamp(0, 1));
      if (context.mounted) step.value = next;
    }

    Future<void> finish() async {
      await preferences.setInt('onboarding.step', 0);
      await preferences.remove('onboarding.urlDraft');
      await preferences.remove('onboarding.returnSection');
      if (!context.mounted) return;
      ref.read(onboardingCompleteProvider.notifier).update(true);
      if (context.mounted) context.go(serverCollectionLocation(targetSection));
    }

    Future<void> openLocal() async {
      if (changingMode.value) return;
      changingMode.value = true;
      try {
        await preferences.remove('onboarding.returnSection');
        if (!context.mounted) return;
        await openLocalCollection(context, ref, targetSection);
      } finally {
        changingMode.value = false;
      }
    }

    void showLocalFinish() {
      localFinish.value = true;
      step.value = 2;
    }

    return Scaffold(
      body: OnboardingBackdrop(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: _OnboardingBody(
                stepState: step,
                activityState: activity,
                requestState: nextRequest,
                move: (next) async {
                  if (localFinish.value) {
                    localFinish.value = false;
                    step.value = 0;
                    return;
                  }
                  await moveTo(next);
                },
                finish: localFinish.value ? openLocal : finish,
                localFinish: localFinish.value,
                skip: localOnly ? openLocal : finish,
                localOnly: localOnly,
                showLocalFinish: showLocalFinish,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StepSwitcher extends StatelessWidget {
  const _StepSwitcher({required this.child});
  final Widget child;

  // Each step slides in from the side and settles while the last one fades.
  @override
  Widget build(BuildContext context) => context.reduceMotion
      ? child
      : AnimatedSwitcher(
          layoutBuilder: newestSwitcherLayout,
          duration: const Duration(milliseconds: 420),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: animation.drive(
                Tween(begin: const Offset(0.08, 0), end: Offset.zero),
              ),
              child: ScaleTransition(
                scale: animation.drive(Tween(begin: 0.97, end: 1)),
                child: child,
              ),
            ),
          ),
          child: child,
        );
}

class _StepDots extends StatelessWidget {
  const _StepDots({required this.count, required this.active});
  final int count;
  final int active;

  @override
  Widget build(BuildContext context) {
    final cs = context.theme.colorScheme;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < count; i++)
          _StepDot(
            width: i == active ? 22 : 8,
            color: i == active
                ? cs.primary
                : cs.onSurface.withValues(alpha: 0.22),
          ),
      ],
    );
  }
}

class _StepDot extends StatelessWidget {
  const _StepDot({required this.width, required this.color});
  final double width;
  final Color color;

  @override
  Widget build(BuildContext context) {
    const margin = EdgeInsets.symmetric(horizontal: 4, vertical: 12);
    final decoration = BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(4),
    );
    return context.reduceMotion
        ? Container(
            margin: margin,
            width: width,
            height: 8,
            decoration: decoration,
          )
        : AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            margin: margin,
            width: width,
            height: 8,
            decoration: decoration,
          );
  }
}

class _NavBar extends StatelessWidget {
  const _NavBar({
    required this.showBack,
    required this.activity,
    required this.isLast,
    required this.onBack,
    required this.onNext,
    this.nextLabel,
  });
  final String? activity;
  final bool showBack;
  final bool isLast;
  final VoidCallback onBack;
  final VoidCallback? onNext;
  final String? nextLabel;

  @override
  Widget build(BuildContext context) {
    final next = BrandButton(
      label: Text(
        nextLabel ?? (isLast ? context.l10n.finish : context.l10n.next),
      ),
      onPressed: activity == null ? onNext : null,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (activity != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Semantics(liveRegion: true, child: Text(activity!)),
                  ),
                ],
              ),
            ),
          showBack
              ? Row(
                  children: [
                    Expanded(
                      child: BrandGlassButton(
                        label: Text(context.l10n.back),
                        onPressed: activity == null ? onBack : null,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(flex: 2, child: next),
                  ],
                )
              : next,
        ],
      ),
    );
  }
}

class _OnboardingBody extends StatelessWidget {
  const _OnboardingBody({
    required this.stepState,
    required this.activityState,
    required this.requestState,
    required this.move,
    required this.finish,
    required this.localFinish,
    required this.skip,
    required this.localOnly,
    required this.showLocalFinish,
  });

  final ValueNotifier<int> stepState;
  final ValueNotifier<String?> activityState;
  final ValueNotifier<int> requestState;
  final Future<void> Function(int next) move;
  final VoidCallback finish;
  final bool localFinish;
  final VoidCallback skip;

  /// iOS: Appearance, then All set, with no server step.
  final bool localOnly;
  final VoidCallback showLocalFinish;

  Widget _dotsRow(BuildContext context, int step, bool desktop) {
    return Stack(
      alignment: Alignment.center,
      children: [
        localOnly
            ? _StepDots(count: 2, active: step == 0 ? 0 : 1)
            : _StepDots(count: OnboardingScreen._stepCount, active: step),
        if (step < OnboardingScreen._stepCount - 1)
          Positioned(
            right: 4,
            child: TextButton(
              onPressed: activityState.value == null ? skip : null,
              style: desktop
                  ? TextButton.styleFrom(
                      textStyle: const TextStyle(fontSize: 16),
                    )
                  : null,
              child: Text(context.l10n.onboardingSkip),
            ),
          ),
      ],
    );
  }

  Widget _stepBody(BuildContext context, int step) {
    return switch (step) {
      0 => const _ThemeStep(),
      1 => ServerStep(
        nextRequest: requestState.value,
        onActivityChanged: (value) {
          if (context.mounted && stepState.value == 1) {
            activityState.value = value;
          }
        },
        onSignedIn: () {
          activityState.value = null;
          stepState.value = 2;
        },
      ),
      _ => const _FinishStep(),
    };
  }

  Widget _navBar(
    BuildContext context,
    int step,
    String? activity,
    bool isLast,
  ) {
    return _NavBar(
      activity: step == 1 ? activity : null,
      showBack: step > 0,
      isLast: isLast,
      onBack: () => move(stepState.value - 1),
      nextLabel: isLast && localFinish ? context.l10n.startReading : null,
      onNext: () {
        if (step == 0 && localOnly) {
          showLocalFinish();
        } else if (step == 1) {
          requestState.value++;
        } else if (isLast) {
          finish();
        } else {
          move(step + 1);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final step = stepState.value;
    final activity = activityState.value;
    final isLast = step == OnboardingScreen._stepCount - 1;
    if (!context.usesDesktopShell) {
      return Column(
        children: [
          const SizedBox(height: 12),
          _dotsRow(context, step, false),
          Expanded(
            child: _StepSwitcher(
              child: SingleChildScrollView(
                key: ValueKey(step),
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
                child: _stepBody(context, step),
              ),
            ),
          ),
          _navBar(context, step, activity, isLast),
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _dotsRow(context, step, true),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: _StepSwitcher(
                    child: KeyedSubtree(
                      key: ValueKey(step),
                      child: _stepBody(context, step),
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                _navBar(context, step, activity, isLast),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ThemeStep extends ConsumerWidget {
  const _ThemeStep();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = context.theme.colorScheme;
    final mode = ref.watch(appThemeModeProvider) ?? ThemeMode.system;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Center(
          child: KuchieCharacterMotion(
            phase: KuchieCharacterPhase.intro,
            width: _shortLandscape(MediaQuery.sizeOf(context)) ? 128 : 220,
          ),
        ),
        const SizedBox(height: 24),
        Text(
          context.l10n.onboardingWelcomeTitle,
          style: context.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          // iOS keeps the library on the device; a server is optional.
          supportsLocalCollection
              ? localText(
                  context,
                  'Your library lives on this iPhone.',
                  'Library Anda tersimpan di iPhone ini.',
                )
              : context.l10n.onboardingWelcomeSubtitle,
          style: TextStyle(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 28),
        Text(context.l10n.appearance, style: context.textTheme.titleMedium),
        const SizedBox(height: 8),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SegmentedButton<ThemeMode>(
            segments: [
              ButtonSegment(
                value: ThemeMode.system,
                icon: const Icon(FluentIcons.dark_theme_24_regular),
                label: Text(context.l10n.themeModeSystem),
              ),
              ButtonSegment(
                value: ThemeMode.light,
                icon: const Icon(FluentIcons.weather_sunny_24_regular),
                label: Text(context.l10n.themeModeLight),
              ),
              ButtonSegment(
                value: ThemeMode.dark,
                icon: const Icon(FluentIcons.weather_moon_24_regular),
                label: Text(context.l10n.themeModeDark),
              ),
            ],
            selected: {mode},
            showSelectedIcon: false,
            onSelectionChanged: (selection) =>
                ref.read(appThemeModeProvider.notifier).update(selection.first),
            style: ButtonStyle(
              backgroundColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.selected)
                    ? cs.secondaryContainer
                    : null,
              ),
              foregroundColor: WidgetStatePropertyAll(cs.onSurface),
              side: WidgetStatePropertyAll(
                BorderSide(color: cs.outlineVariant),
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        ThemeSelector(
          // The phone page pads its column by 24; the cards run to the edge.
          // Elsewhere only the first card's own room lies outside the column.
          bleed: context.usesDesktopShell ? 6 : 24,
          title: Text(
            context.l10n.onboardingChooseTheme,
            style: context.textTheme.titleMedium,
          ),
        ),
      ],
    );
  }
}

enum _TestState {
  idle,
  searching,
  testing,
  signingIn,
  connected,

  needsLogin,

  failed,

  /// Web cannot use this server mode across origins.
  unsupportedAuth,

  notSuwayomi,
}

final onboardingHttpClientProvider = Provider<http.Client Function()>(
  (Ref ref) => http.Client.new,
);

/// Accepts confirmed Suwayomi or Basic-gated hosts; closes [client].
@visibleForTesting
Future<DiscoveredServer?> confirmLanServer(
  String url, {
  required http.Client client,
  Map<String, String>? extraHeaders,
}) async {
  try {
    final result = await probeServer(
      url,
      client: client,
      extraHeaders: extraHeaders,
    );
    if (!result.confirmed && !result.basicGated) return null;
    return DiscoveredServer(
      url: url,
      name: result.serverName,
      version: result.serverVersion,
    );
  } catch (_) {
    return null;
  } finally {
    client.close();
  }
}

final lanServerScanProvider =
    Provider<Future<List<DiscoveredServer>> Function()>(
      (ref) =>
          () => discoverServersOnLan(
            confirm: (url) => confirmLanServer(
              url,
              client: ref.read(onboardingHttpClientProvider)(),
              extraHeaders: ref.read(customHttpHeadersProvider).value,
            ),
          ),
    );

String _serverLabel(DiscoveredServer server) {
  final name = server.name?.trim();
  final version = server.version?.trim().replaceFirst(RegExp(r'^[vV]'), '');
  if (name == null || name.isEmpty) return server.address;
  final titled = (version == null || version.isEmpty)
      ? name
      : '$name v$version';
  return '$titled · ${server.address}';
}

class _ServerPickerSheet extends StatelessWidget {
  const _ServerPickerSheet({required this.servers});

  final List<DiscoveredServer> servers;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppSheetHeader(title: context.l10n.onboardingChooseServer),
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: 8),
            itemCount: servers.length,
            itemBuilder: (context, index) {
              final server = servers[index];
              return ListTile(
                leading: const Icon(FluentIcons.server_24_regular),
                title: Text(_serverLabel(server)),
                onTap: () => Navigator.pop(context, server),
              );
            },
          ),
        ),
      ],
    );
  }
}

class ServerStep extends HookConsumerWidget {
  const ServerStep({
    super.key,
    required this.nextRequest,
    required this.onActivityChanged,
    required this.onSignedIn,
    this.host = ServerStepHost.onboarding,
  });

  /// Where the step keeps its drafts and how it finishes signing in.
  final ServerStepHost host;
  final ValueChanged<String?> onActivityChanged;
  final int nextRequest;
  final VoidCallback onSignedIn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = context.theme.colorScheme;
    final isWeb = ref.watch(isWebProvider);
    final preferences = ref.watch(sharedPreferencesProvider);
    final urlController = useTextEditingController(
      text:
          preferences.getString('${host.prefix}.urlDraft') ??
          () {
            final stored = ref.read(serverExternalUrlProvider);
            return (stored == null || stored == DBKeys.serverUrl.initial)
                ? ''
                : stored;
          }(),
    );
    final pendingProbe = useMemoized(
      () => preferences.getString('${host.prefix}.pendingProbe'),
    );
    final state = useState(_TestState.idle);
    final version = useState<String?>(null);
    final errorDetail = useState<String?>(null);
    final resolvedUrl = useState<String?>(null);
    final userController = useTextEditingController();
    final passController = useTextEditingController();
    final authChoice = useState(onboardingAuthChoices(isWeb: isWeb).first);
    // A manual auth choice must take precedence over detection.
    final userChangedAuth = useState(false);
    final credsRejected = useState(false);
    final unsupportedAfterLogin = useState(false);
    final unsupportedFromNotFound = useState(false);
    final serverAccountCapability = useState(AccountCapability.unknown);
    final capabilityGeneration = useRef(0);
    final showAccountCodes =
        authChoice.value == AuthType.uiLogin &&
        (ref.watch(authTypeKeyProvider) != AuthType.uiLogin ||
            ref.watch(settledAccountAccessProvider).capability !=
                AccountCapability.unsupported) &&
        serverAccountCapability.value != AccountCapability.unsupported;

    void applyDetectedAuth(AuthType? detected) {
      if (!userChangedAuth.value) {
        authChoice.value =
            detected ?? (isWeb ? AuthType.uiLogin : AuthType.basic);
      }
    }

    void resetToIdle() {
      if (state.value != _TestState.idle) {
        state.value = _TestState.idle;
      }
    }

    Future<void> refreshServerAccountCapability(
      String base,
      http.Client client,
    ) async {
      if (authChoice.value != AuthType.uiLogin) return;
      final generation = ++capabilityGeneration.value;
      final capability = await probeServerAccountCapability(
        base,
        client: client,
        headers: ref.read(customHttpHeadersProvider).value,
      );
      if (!context.mounted) return;
      if (generation != capabilityGeneration.value) return;
      if (base != resolvedUrl.value) return;
      serverAccountCapability.value = capability;
    }

    Future<void> adopt(String url) async {
      resolvedUrl.value = url;
      final ports = ref.read(serverPortToggleProvider.notifier);
      await ports.update(false);
      if (!context.mounted) return;
      await ref.read(serverExternalUrlProvider.notifier).update(url);
      if (!context.mounted) return;
      if (urlController.text != url) urlController.text = url;
    }

    Future<void> openCodeDialog(AccountCodeMode mode) async {
      final base = resolvedUrl.value;
      if (base == null || base.isEmpty) return;
      await showDialog<void>(
        context: context,
        builder: (_) => AccountCodeDialog(
          mode: mode,
          onSubmit: ({required code, username, required password}) async {
            await host.finishSignIn(ref, () async {
              await adopt(base);
              await ref
                  .read(accountActionsProvider)
                  .redeemCode(
                    code: code,
                    username: username,
                    password: password,
                  );
            });
          },
        ),
        animationStyle: context.motionStyle,
      );
      if (context.mounted && host.signedIn(preferences)) {
        onSignedIn();
      }
    }

    Future<bool> validateCredentials(String base, http.Client client) async {
      final user = userController.text.trim();
      final pass = passController.text;
      if (user.isEmpty || pass.isEmpty) return false;
      if (authChoice.value == AuthType.none) return false;
      // Basic auth must confirm Suwayomi and authorize a protected query; public aboutServer is insufficient.
      if (authChoice.value == AuthType.basic) {
        final extra = ref.read(customHttpHeadersProvider).value;
        if (!await basicAuthConfirms(
          base,
          client: client,
          username: user,
          password: pass,
          extraHeaders: extra,
        )) {
          return false;
        }
        if (!await authProbeAuthorized(
          base,
          client: client,
          basic: '$user:$pass',
          extraHeaders: extra,
        )) {
          return false;
        }
      }
      try {
        final coordinator = ref.read(authCoordinatorProvider.notifier);
        if (authChoice.value == AuthType.uiLogin) {
          await coordinator.verifyUiCredentials(
            gqlClient: GraphQLClient(
              link: HttpLink(
                graphqlUriFor(base).toString(),
                httpClient: client,
                httpResponseDecoder: kuchieHttpResponseDecoder,
                defaultHeaders:
                    ref.read(customHttpHeadersProvider).value ?? const {},
              ),
              cache: GraphQLCache(store: InMemoryStore()),
            ),
            username: user,
            password: pass,
          );
        } else if (authChoice.value == AuthType.simpleLogin) {
          await coordinator.verifySimpleCredentials(
            serverBaseUrl: base,
            username: user,
            password: pass,
          );
        }
        await host.finishSignIn(ref, () async {
          await adopt(base);
          await performSignIn(
            ref,
            authType: authChoice.value,
            serverBaseUrl: base,
            username: user,
            password: pass,
          );
        });
      } catch (e) {
        if (e is UiLoginTokenRejected) unsupportedAfterLogin.value = true;
        return false;
      }
      if (context.mounted) onSignedIn();
      return true;
    }

    Future<void> completeConnection() async {
      final base = resolvedUrl.value;
      if (base == null) return;
      await host.finishSignIn(ref, () async {
        await adopt(base);
        // It asks for no sign-in: the last server's must not stay behind.
        if (!context.mounted ||
            (ref.read(authTypeKeyProvider) ?? AuthType.none) == AuthType.none) {
          return;
        }
        await ref.read(authModeReconcilerProvider).dropSignIn();
      });
      if (context.mounted) onSignedIn();
    }

    Future<void> markConnected() async {
      state.value = _TestState.connected;

      if (preferences.getBool('${host.prefix}.advanceAfterProbe') == true) {
        await completeConnection();
      }
    }

    Future<void> testWeb() async {
      final typed = urlController.text.trim();
      if (typed.isBlank) return;
      final url = validServerBaseUrl(typed);
      if (url == null) {
        errorDetail.value = context.l10n.invalidProp(context.l10n.serverUrl);
        state.value = _TestState.failed;

        return;
      }
      state.value = _TestState.testing;
      version.value = null;
      errorDetail.value = null;
      credsRejected.value = false;
      unsupportedAfterLogin.value = false;
      unsupportedFromNotFound.value = false;
      capabilityGeneration.value++;
      serverAccountCapability.value = AccountCapability.unknown;

      final client = ref.read(onboardingHttpClientProvider)();
      try {
        final graphQl = GraphQLClient(
          link: HttpLink(
            graphqlUriFor(url).toString(),
            httpClient: client,
            httpResponseDecoder: kuchieHttpResponseDecoder,
            defaultHeaders:
                ref.read(customHttpHeadersProvider).value ?? const {},
          ),
          cache: GraphQLCache(store: InMemoryStore()),
        );
        final result = await graphQl.query(
          QueryOptions(
            document: gql(kAboutProbeQuery),
            fetchPolicy: FetchPolicy.noCache,
          ),
        );
        if (!context.mounted) return;
        final about = result.data?['aboutServer'];
        if (result.hasException || about == null) {
          final failure = result.exception;
          if (webServerAuthUnsupported(
            aboutError: failure,
            detectedAuthType: null,
          )) {
            unsupportedFromNotFound.value =
                failure != null && isBasicGatedNotFound(failure);
            state.value = _TestState.unsupportedAuth;

            return;
          }
          errorDetail.value = failure?.toString();
          state.value = _TestState.failed;

          return;
        }
        version.value = about['version'] as String?;
        resolvedUrl.value = url;
        final probe = await webAuthProbe(
          url,
          client: client,
          extraHeaders: ref.read(customHttpHeadersProvider).value,
        );
        if (!probe.required) {
          await markConnected();
          return;
        }
        if (webServerAuthUnsupported(
          aboutError: null,
          detectedAuthType: probe.detected,
        )) {
          state.value = _TestState.unsupportedAuth;

          return;
        }
        applyDetectedAuth(probe.detected);
        final hasCreds =
            userController.text.trim().isNotEmpty &&
            passController.text.isNotEmpty;
        if (hasCreds && await validateCredentials(url, client)) return;
        if (!context.mounted) return;
        if (unsupportedAfterLogin.value) {
          state.value = _TestState.unsupportedAuth;

          return;
        }
        if (hasCreds) credsRejected.value = true;
        state.value = _TestState.needsLogin;

        await refreshServerAccountCapability(url, client);
      } catch (e) {
        if (!context.mounted) return;
        errorDetail.value = e.toString();
        state.value = _TestState.failed;
      } finally {
        client.close();
      }
    }

    Future<void> testConnection() async {
      final input = urlController.text.trim();
      if (input.isBlank) {
        errorDetail.value = context.l10n.onboardingEnterAddress;
        state.value = _TestState.failed;

        return;
      }
      if (validServerBaseUrl(input) == null) {
        errorDetail.value = context.l10n.invalidProp(context.l10n.serverUrl);
        state.value = _TestState.failed;

        if (context.mounted) {
          await preferences.setString('${host.prefix}.pendingProbe', '');
          await preferences.setBool('${host.prefix}.advanceAfterProbe', false);
        }
        return;
      }
      state.value = _TestState.testing;
      version.value = null;
      errorDetail.value = null;
      credsRejected.value = false;
      unsupportedAfterLogin.value = false;
      unsupportedFromNotFound.value = false;
      capabilityGeneration.value++;
      serverAccountCapability.value = AccountCapability.unknown;

      final sessionIsCurrent = ref
          .read(authCredentialsStoreProvider.notifier)
          .captureSession();
      await preferences.setString('${host.prefix}.pendingProbe', input);
      if (!context.mounted) return;
      if (isWeb) {
        try {
          await testWeb();
        } finally {
          if (context.mounted && sessionIsCurrent()) {
            await preferences.setString('${host.prefix}.pendingProbe', '');
            await preferences.setBool(
              '${host.prefix}.advanceAfterProbe',
              false,
            );
          }
        }
        return;
      }

      final client = ref.read(onboardingHttpClientProvider)();
      try {
        Future<ResolvedServer> resolve() => resolveServer(
          input,
          client: client,
          extraHeaders: ref.read(customHttpHeadersProvider).value,
        );
        // A local address may fail only because iOS is still asking for
        // Local Network permission: keep trying until it's answered.
        final result = localNetworkBlockedHint(input) == null
            ? await resolve()
            : await retryWhileLocalNetworkPrompt(
                resolve,
                succeeded: (r) => r.outcome != ResolveOutcome.notReached,
                keepWaiting: () =>
                    context.mounted && state.value == _TestState.testing,
              );
        if (!context.mounted) return;
        switch (result.outcome) {
          case ResolveOutcome.notReached:
            if (localNetworkBlockedHint(input) case final hint?
                when context.mounted) {
              errorDetail.value = hint(context);
            }
            state.value = _TestState.failed;

          case ResolveOutcome.reachedUnconfirmed:
            resolvedUrl.value = result.baseUrl;
            state.value = _TestState.notSuwayomi;

          case ResolveOutcome.found:
          case ResolveOutcome.basicGated:
            resolvedUrl.value = result.baseUrl;
            if (urlController.text != result.baseUrl) {
              urlController.text = result.baseUrl;
            }
            version.value = result.serverVersion;
            final needsLogin =
                result.outcome == ResolveOutcome.basicGated ||
                result.authMode == ProbeAuthMode.authRequired;
            if (!needsLogin) {
              await markConnected();
            } else {
              applyDetectedAuth(result.detectedAuthType);
              final hasCreds =
                  userController.text.trim().isNotEmpty &&
                  passController.text.isNotEmpty;
              if (hasCreds &&
                  await validateCredentials(result.baseUrl, client)) {
                return;
              }
              if (!context.mounted) return;
              if (hasCreds) credsRejected.value = true;
              state.value = _TestState.needsLogin;

              await refreshServerAccountCapability(result.baseUrl, client);
            }
        }
      } catch (e) {
        if (!context.mounted) return;
        errorDetail.value = e.toString();
        state.value = _TestState.failed;
      } finally {
        client.close();
        if (context.mounted && sessionIsCurrent()) {
          await preferences.setString('${host.prefix}.pendingProbe', '');
          await preferences.setBool('${host.prefix}.advanceAfterProbe', false);
        }
      }
    }

    useEffect(() {
      if (pendingProbe?.isNotEmpty == true) {
        Future.microtask(() async {
          if (!context.mounted) return;
          urlController.text = pendingProbe!;
          await testConnection();
        });
      }
      return null;
    }, const []);

    Future<void> searchNetwork() async {
      if (isWeb) return;
      final noServerMsg = context.l10n.onboardingNoServerFound;
      state.value = _TestState.searching;
      errorDetail.value = null;

      List<DiscoveredServer> found;
      Future<List<DiscoveredServer>> scan() async {
        try {
          return await ref.read(lanServerScanProvider)();
        } catch (_) {
          return const [];
        }
      }

      // The first scan may run while iOS asks for Local Network permission.
      found = Platform.isIOS
          ? await retryWhileLocalNetworkPrompt(
              scan,
              succeeded: (servers) => servers.isNotEmpty,
              keepWaiting: () =>
                  context.mounted && state.value == _TestState.searching,
            )
          : await scan();
      if (!context.mounted) return;
      if (found.isEmpty) {
        errorDetail.value = Platform.isIOS
            ? '$noServerMsg\n\n${context.l10n.onboardingLocalNetworkHint}'
            : noServerMsg;
        state.value = _TestState.failed;

        return;
      }
      var chosen = found.first;
      if (found.length > 1) {
        resetToIdle();
        final picked = await showAppBottomSheet<DiscoveredServer>(
          context: context,
          builder: (_) => _ServerPickerSheet(servers: found),
        );
        if (!context.mounted) return;
        if (picked == null) return;
        chosen = picked;
      }
      urlController.text = chosen.url;
      await testConnection();
    }

    Future<void> signIn() async {
      final base = resolvedUrl.value ?? urlController.text.trim();
      final user = userController.text.trim();
      final pass = passController.text;
      if (base.isEmpty || user.isEmpty || pass.isEmpty) {
        credsRejected.value = true;
        return;
      }
      credsRejected.value = false;
      unsupportedAfterLogin.value = false;
      unsupportedFromNotFound.value = false;
      state.value = _TestState.signingIn;
      final client = ref.read(onboardingHttpClientProvider)();
      bool ok = false;
      try {
        ok = await validateCredentials(base, client);
      } catch (_) {
        ok = false;
      } finally {
        client.close();
      }
      if (ok || !context.mounted) return;
      if (unsupportedAfterLogin.value) {
        state.value = _TestState.unsupportedAuth;

        return;
      }
      credsRejected.value = true;
      state.value = _TestState.needsLogin;
    }

    useEffect(() {
      if (nextRequest == 0) return null;
      Future.microtask(() async {
        if (!context.mounted ||
            state.value == _TestState.testing ||
            state.value == _TestState.signingIn ||
            state.value == _TestState.searching) {
          return;
        }
        if (state.value == _TestState.connected) {
          await completeConnection();
        } else if (state.value == _TestState.needsLogin) {
          await signIn();
        } else {
          if (urlController.text.trim().isNotEmpty) {
            await preferences.setBool('${host.prefix}.advanceAfterProbe', true);
          }
          if (context.mounted) await testConnection();
        }
      });
      return null;
    }, [nextRequest]);

    final busy =
        state.value == _TestState.testing ||
        state.value == _TestState.signingIn ||
        state.value == _TestState.searching;
    final authModes = [
      for (final mode in onboardingAuthChoices(isWeb: isWeb))
        (
          value: mode,
          title: switch (mode) {
            AuthType.basic => context.l10n.onboardingAuthModeBasic,
            AuthType.simpleLogin => context.l10n.onboardingAuthModeSimple,
            AuthType.uiLogin => context.l10n.onboardingAuthModeUi,
            AuthType.none => context.l10n.authTypeNone,
          },
        ),
    ];
    void selectAuth(AuthType? mode) {
      if (mode == null) return;
      userChangedAuth.value = true;
      authChoice.value = mode;
      credsRejected.value = false;
      unsupportedAfterLogin.value = false;
      unsupportedFromNotFound.value = false;
      capabilityGeneration.value++;
      serverAccountCapability.value = AccountCapability.unknown;
      final base = resolvedUrl.value;
      if (mode == AuthType.uiLogin &&
          (state.value == _TestState.needsLogin ||
              state.value == _TestState.signingIn) &&
          base != null &&
          base.isNotEmpty) {
        final probeClient = ref.read(onboardingHttpClientProvider)();
        refreshServerAccountCapability(
          base,
          probeClient,
        ).whenComplete(probeClient.close);
      }
    }

    final testStatus = _buildTestStatus(
      context,
      cs,
      state.value,
      resolvedUrl.value,
      version.value,
      errorDetail.value,
      validServerBaseUrl(urlController.text.trim()) != null &&
          shouldSuggestHttps(urlController.text.trim()),
      unsupportedFromNotFound.value,
    );

    final activity = switch (state.value) {
      _TestState.testing => context.l10n.onboardingCheckingConnection,
      _TestState.signingIn => context.l10n.onboardingSigningIn,
      _TestState.searching => context.l10n.onboardingSearching,
      _ => null,
    };
    useEffect(() {
      Future.microtask(() {
        if (context.mounted) onActivityChanged(activity);
      });
      return null;
    }, [activity]);

    if (host.iosHeader case final header? when settingsUseIOSGroups(context)) {
      return _iosServerStep(
        context,
        header: header(
          context,
          context.l10n.onboardingServerTitle,
          host.intro?.call(context),
        ),
        busy: busy,
        isWeb: isWeb,
        state: state,
        urlController: urlController,
        userController: userController,
        passController: passController,
        onUrlChanged: (value) {
          preferences.setString('${host.prefix}.urlDraft', value);
          capabilityGeneration.value++;
          serverAccountCapability.value = AccountCapability.unknown;
          resetToIdle();
        },
        searchNetwork: searchNetwork,
        testConnection: testConnection,
        signIn: signIn,
        authModes: authModes,
        authChoice: authChoice.value,
        selectAuth: selectAuth,
        status: _buildTestStatus(
          context,
          cs,
          state.value,
          resolvedUrl.value,
          version.value,
          errorDetail.value,
          validServerBaseUrl(urlController.text.trim()) != null &&
              shouldSuggestHttps(urlController.text.trim()),
          unsupportedFromNotFound.value,
          ios: true,
          typedUrl: urlController.text.trim(),
        ),
        credsRejected: credsRejected.value,
        showAccountCodes: showAccountCodes,
        openCodeDialog: openCodeDialog,
        webLoginHint:
            isWeb &&
            !isSameOriginServer(
              pageOrigin: pageOriginOrNull(),
              serverAddress:
                  (resolvedUrl.value != null && resolvedUrl.value!.isNotEmpty)
                  ? resolvedUrl.value!
                  : urlController.text.trim(),
            ),
        openHelp: () => launchUrlInWeb(
          context,
          AppUrls.serverHelp.url,
          ref.read(toastProvider),
        ),
        headers: ref.watch(customHttpHeadersProvider).value?.length ?? 0,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        if (host.stepLabel) ...[
          Text(
            context.l10n.onboardingServerStepLabel,
            style: TextStyle(
              color: cs.primary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
        ],
        Text(
          context.l10n.onboardingServerTitle,
          style: context.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        if (host.intro case final intro?) ...[
          const SizedBox(height: 6),
          Text(
            intro(context),
            style: context.textTheme.bodyMedium?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: 20),
        TextField(
          controller: urlController,
          enabled: !busy,
          keyboardType: TextInputType.url,
          autocorrect: false,
          decoration: InputDecoration(
            labelText: context.l10n.serverUrl,
            hintText: 'http://192.168.0.10:4567',
            border: const OutlineInputBorder(),
            prefixIcon: const Icon(FluentIcons.server_24_regular),
          ),
          onChanged: (value) {
            preferences.setString('${host.prefix}.urlDraft', value);
            capabilityGeneration.value++;
            serverAccountCapability.value = AccountCapability.unknown;
            resetToIdle();
          },
        ),
        if (!isWeb)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: busy ? null : searchNetwork,
              icon: state.value == _TestState.searching
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(FluentIcons.search_24_regular, size: 18),
              label: Text(
                state.value == _TestState.searching
                    ? context.l10n.onboardingSearching
                    : context.l10n.onboardingSearchNetwork,
              ),
            ),
          ),
        Text(
          context.l10n.onboardingServerPortHint,
          style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
        ),
        const SizedBox(height: 8),
        // Proxy access headers must be set before probing.
        const CustomHeadersSection(compact: true),
        const SizedBox(height: 12),
        // Secondary like Back, so the gradient Next stays the one main action.
        BrandGlassButton(
          onPressed: busy ? null : testConnection,
          icon: state.value == _TestState.testing
              ? SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: cs.primary,
                  ),
                )
              : const Icon(FluentIcons.wifi_1_24_regular),
          label: Text(
            state.value == _TestState.testing
                ? context.l10n.onboardingCheckingConnection
                : context.l10n.onboardingTestConnection,
          ),
        ),
        const SizedBox(height: 12),
        if (testStatus.isNotEmpty)
          KuchieMotionReveal(
            key: ValueKey(state.value),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: testStatus,
            ),
          ),
        if (state.value == _TestState.needsLogin ||
            state.value == _TestState.signingIn) ...[
          const SizedBox(height: 12),
          AppleGlassDropdown<AuthType>(
            id: 'onboarding-auth-mode',
            label: context.l10n.onboardingAuthMode,
            showLabel: true,
            value: authChoice.value,
            options: authModes,
            onSelected: selectAuth,
            fallback: DropdownMenu<AuthType>(
              // Key by selection so the control reseeds after auth detection.
              key: ValueKey(authChoice.value),
              initialSelection: authChoice.value,
              expandedInsets: EdgeInsets.zero,
              requestFocusOnTap: false,
              label: Text(context.l10n.onboardingAuthMode),
              leadingIcon: const Icon(FluentIcons.shield_24_regular),
              trailingIcon: const Icon(FluentIcons.caret_down_24_filled),
              inputDecorationTheme: const InputDecorationTheme(
                border: OutlineInputBorder(),
              ),
              dropdownMenuEntries: [
                for (final mode in authModes)
                  DropdownMenuEntry(value: mode.value, label: mode.title),
              ],
              onSelected: selectAuth,
            ),
          ),
          if (isWeb &&
              !isSameOriginServer(
                pageOrigin: pageOriginOrNull(),
                serverAddress:
                    (resolvedUrl.value != null && resolvedUrl.value!.isNotEmpty)
                    ? resolvedUrl.value!
                    : urlController.text.trim(),
              ))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                context.l10n.webUiLoginOnlyHint,
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
              ),
            ),
          const SizedBox(height: 8),
          TextField(
            controller: userController,
            enabled: !busy,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: context.l10n.userName,
              border: const OutlineInputBorder(),
              prefixIcon: const Icon(FluentIcons.person_24_regular),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: passController,
            enabled: !busy,
            obscureText: true,
            decoration: InputDecoration(
              labelText: context.l10n.password,
              border: const OutlineInputBorder(),
              prefixIcon: const Icon(FluentIcons.lock_closed_24_regular),
            ),
            onSubmitted: (_) => signIn(),
          ),
          if (showAccountCodes)
            Wrap(
              children: [
                TextButton(
                  onPressed: busy
                      ? null
                      : () => openCodeDialog(AccountCodeMode.registration),
                  child: Text(context.l10n.accountRegistrationTitle),
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () => openCodeDialog(AccountCodeMode.recovery),
                  child: Text(context.l10n.accountRecoveryTitle),
                ),
              ],
            ),
          if (credsRejected.value) ...[
            const SizedBox(height: 8),
            _StatusRow(
              color: cs.error,
              icon: FluentIcons.error_circle_24_regular,
              text: context.l10n.onboardingCredsRejected,
            ),
          ],
          const SizedBox(height: 12),
          BrandGlassButton(
            onPressed: busy ? null : signIn,
            icon: busy
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: cs.primary,
                    ),
                  )
                : const Icon(FluentIcons.arrow_enter_20_regular),
            label: Text(
              state.value == _TestState.signingIn
                  ? context.l10n.onboardingSigningIn
                  : context.l10n.onboardingSignIn,
            ),
          ),
        ],
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () {
              launchUrlInWeb(
                context,
                AppUrls.serverHelp.url,
                ref.read(toastProvider),
              );
            },
            icon: const Icon(FluentIcons.open_24_regular, size: 18),
            label: Text(context.l10n.onboardingNoServerLink),
          ),
        ),
      ],
    );
  }
}

List<Widget> _buildTestStatus(
  BuildContext context,
  ColorScheme cs,
  _TestState state,
  String? url,
  String? version,
  String? errorDetail,
  bool suggestHttps,
  bool unsupportedFromNotFound, {
  bool ios = false,
  String? typedUrl,
}) {
  final addr = (url != null && url.isNotEmpty) ? displayAddress(url) : null;
  // iOS: the address row already shows where it was found, unless the
  // server answered somewhere else.
  final typed = validServerBaseUrl(typedUrl ?? '');
  final showFoundAt =
      !ios || typed == null || addr == null || displayAddress(typed) != addr;
  switch (state) {
    case _TestState.idle:
    case _TestState.testing:
    case _TestState.signingIn:
    case _TestState.searching:
      return const [];

    case _TestState.connected:
      return [
        _StatusRow(
          color: BrandColors.of(context).success,
          icon: ios
              ? FluentIcons.checkmark_circle_16_filled
              : FluentIcons.checkmark_circle_24_regular,
          text: (version != null && version.isNotEmpty)
              // The server version includes "v"; localization supplies its own prefix.
              ? context.l10n.onboardingConnected(
                  version.startsWith('v') ? version.substring(1) : version,
                )
              : context.l10n.onboardingResolvedAddress(addr ?? ''),
        ),
        if (addr != null && showFoundAt) ...[
          const SizedBox(height: 6),
          _StatusRow(
            color: cs.onSurfaceVariant,
            icon: FluentIcons.server_24_regular,
            text: context.l10n.onboardingFoundAt(addr),
          ),
        ],
      ];

    case _TestState.needsLogin:
      return [
        _StatusRow(
          color: cs.tertiary,
          icon: FluentIcons.lock_closed_24_regular,
          text: context.l10n.onboardingNeedsLogin,
        ),
        if (addr != null) ...[
          const SizedBox(height: 6),
          _StatusRow(
            color: cs.onSurfaceVariant,
            icon: FluentIcons.server_24_regular,
            text: context.l10n.onboardingFoundAt(addr),
          ),
        ],
      ];

    case _TestState.unsupportedAuth:
      return [
        _StatusRow(
          color: cs.tertiary,
          icon: FluentIcons.lock_closed_24_regular,
          text: unsupportedFromNotFound
              ? context.l10n.webServerAuthUnconfirmed
              : context.l10n.webUnsupportedAuthMode,
        ),
      ];

    case _TestState.notSuwayomi:
      return [
        _StatusRow(
          color: cs.tertiary,
          icon: FluentIcons.question_circle_24_regular,
          text: context.l10n.onboardingResolvedUnconfirmed(addr ?? ''),
        ),
      ];

    case _TestState.failed:
      return [
        _StatusRow(
          color: cs.error,
          icon: FluentIcons.error_circle_24_regular,
          text: (errorDetail?.isNotEmpty ?? false)
              ? errorDetail!
              : context.l10n.onboardingNotReached,
        ),
        if (suggestHttps) ...[
          const SizedBox(height: 6),
          _StatusRow(
            color: cs.onSurfaceVariant,
            icon: FluentIcons.lightbulb_24_regular,
            text: context.l10n.onboardingNotReachedHttpsHint,
          ),
        ],
        if (errorDetail?.contains(context.l10n.onboardingLocalNetworkHint) ??
            false)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              icon: const Icon(FluentIcons.settings_24_regular),
              label: Text(context.l10n.onboardingOpenSettings),
              // Opens Kuchie's page in Settings, where Local Network is.
              onPressed: () => launchUrl(Uri.parse('app-settings:')),
            ),
          ),
      ];
  }
}

/// The address step as iOS Settings groups (design: SyncFlow, Address):
/// the address with Search and Test as rows, then the sign-in method and
/// the connection's headers, then what the test found. Same fields and
/// actions as the plain layout.
Widget _iosServerStep(
  BuildContext context, {
  required Widget header,
  required bool busy,
  required bool isWeb,
  required ValueNotifier<_TestState> state,
  required TextEditingController urlController,
  required TextEditingController userController,
  required TextEditingController passController,
  required ValueChanged<String> onUrlChanged,
  required Future<void> Function() searchNetwork,
  required Future<void> Function() testConnection,
  required Future<void> Function() signIn,
  required List<({AuthType value, String title})> authModes,
  required AuthType authChoice,
  required void Function(AuthType? mode) selectAuth,
  required List<Widget> status,
  required bool credsRejected,
  required bool showAccountCodes,
  required Future<void> Function(AccountCodeMode mode) openCodeDialog,
  required bool webLoginHint,
  required VoidCallback openHelp,
  required int headers,
}) {
  final cs = context.theme.colorScheme;
  final l10n = context.l10n;
  final askLogin =
      state.value == _TestState.needsLogin ||
      state.value == _TestState.signingIn;
  final connected = state.value == _TestState.connected;

  Widget field(
    TextEditingController controller, {
    required String hint,
    bool obscure = false,
    TextInputType? type,
    ValueChanged<String>? onChanged,
    ValueChanged<String>? onSubmitted,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: TextField(
      controller: controller,
      enabled: !busy,
      keyboardType: type,
      autocorrect: false,
      enableSuggestions: false,
      obscureText: obscure,
      style: const TextStyle(fontSize: 17),
      decoration: InputDecoration(
        hintText: hint,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        disabledBorder: InputBorder.none,
        filled: false,
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
      ),
      onChanged: onChanged,
      onSubmitted: onSubmitted,
    ),
  );

  Widget action(
    String title,
    VoidCallback? onTap, {
    bool working = false,
  }) => ListTile(
    enabled: onTap != null,
    title: Text(
      title,
      style: TextStyle(color: onTap == null ? cs.onSurfaceVariant : cs.primary),
    ),
    trailing: working
        ? SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2, color: cs.primary),
          )
        : null,
    onTap: onTap,
  );

  void pickAuth() => Navigator.of(context).push(
    AppPageRoute<void>(
      builder: (page) => SettingsListPage(
        title: l10n.onboardingAuthMode,
        children: [
          SettingsGroupCard(
            children: [
              // The server answered without one: that is the method now.
              if (connected)
                SettingsCheckRow(
                  title: l10n.authTypeNone,
                  selected: true,
                  onTap: () => Navigator.of(page).pop(),
                ),
              for (final mode in authModes)
                SettingsCheckRow(
                  title: mode.title,
                  selected: !connected && mode.value == authChoice,
                  onTap: () {
                    selectAuth(mode.value);
                    // Chosen by hand: ask for the account.
                    if (state.value == _TestState.connected) {
                      state.value = _TestState.needsLogin;
                    }
                    Navigator.of(page).pop();
                  },
                ),
            ],
          ),
        ],
      ),
    ),
  );

  void editHeaders() => Navigator.of(context).push(
    AppPageRoute<void>(
      builder: (_) => SettingsListPage(
        title: l10n.customHeaders,
        children: const [CustomHeadersSection()],
      ),
    ),
  );

  final authTitle = connected
      ? l10n.authTypeNone
      : authModes.where((mode) => mode.value == authChoice).firstOrNull?.title;

  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      header,
      SettingsGroupHeading(label: l10n.serverUrl),
      SettingsGroupCard(
        children: [
          Semantics(
            label: l10n.serverUrl,
            child: field(
              urlController,
              hint: 'http://192.168.0.10:4567',
              type: TextInputType.url,
              onChanged: onUrlChanged,
            ),
          ),
          if (!isWeb)
            action(
              state.value == _TestState.searching
                  ? l10n.onboardingSearching
                  : l10n.onboardingSearchNetwork,
              busy ? null : searchNetwork,
              working: state.value == _TestState.searching,
            ),
          action(
            state.value == _TestState.testing
                ? l10n.onboardingCheckingConnection
                : l10n.onboardingTestConnection,
            busy ? null : testConnection,
            working: state.value == _TestState.testing,
          ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(32, 7, 32, 0),
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(text: '${l10n.onboardingServerPortHint} '),
              WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                child: Semantics(
                  link: true,
                  child: GestureDetector(
                    onTap: openHelp,
                    child: Text(
                      l10n.onboardingNoServerLink,
                      style: TextStyle(fontSize: 13, color: cs.primary),
                    ),
                  ),
                ),
              ),
            ],
          ),
          style: TextStyle(
            fontSize: 13,
            height: 1.35,
            color: cs.onSurfaceVariant,
          ),
        ),
      ),
      const SizedBox(height: 24),
      SettingsGroupCard(
        children: [
          if (connected || askLogin)
            SettingsChoiceTile(
              title: l10n.onboardingAuthMode,
              value: authTitle,
              onTap: busy ? null : pickAuth,
            ),
          // Proxy access headers, set before the test.
          SettingsChoiceTile(
            title: l10n.customHeaders,
            value: headers == 0 ? null : '$headers',
            onTap: editHeaders,
          ),
        ],
      ),
      if (askLogin) ...[
        if (webLoginHint) SettingsGroupFooter(l10n.webUiLoginOnlyHint),
        const SizedBox(height: 24),
        SettingsGroupCard(
          children: [
            field(userController, hint: l10n.userName),
            field(
              passController,
              hint: l10n.password,
              obscure: true,
              onSubmitted: (_) => signIn(),
            ),
            action(
              state.value == _TestState.signingIn
                  ? l10n.onboardingSigningIn
                  : l10n.onboardingSignIn,
              busy ? null : signIn,
              working: state.value == _TestState.signingIn,
            ),
            if (showAccountCodes) ...[
              action(
                l10n.accountRegistrationTitle,
                busy
                    ? null
                    : () => openCodeDialog(AccountCodeMode.registration),
              ),
              action(
                l10n.accountRecoveryTitle,
                busy ? null : () => openCodeDialog(AccountCodeMode.recovery),
              ),
            ],
          ],
        ),
        if (credsRejected)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: _StatusRow(
              color: cs.error,
              icon: FluentIcons.error_circle_24_regular,
              text: l10n.onboardingCredsRejected,
            ),
          ),
      ],
      if (status.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: DefaultTextStyle.merge(
            style: const TextStyle(fontSize: 15),
            child: KuchieMotionReveal(
              key: ValueKey(state.value),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: status,
              ),
            ),
          ),
        ),
    ],
  );
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({
    required this.color,
    required this.icon,
    required this.text,
  });
  final Color color;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color, size: 18),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text, style: TextStyle(color: color)),
        ),
      ],
    );
  }
}

class _FinishStep extends StatelessWidget {
  const _FinishStep();

  @override
  Widget build(BuildContext context) {
    final cs = context.theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: FlyingKuchie(
        title: Text(
          context.l10n.onboardingDoneTitle,
          textAlign: TextAlign.center,
          style: context.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
          ),
        ),
        subtitle: Text(
          context.l10n.onboardingDoneSubtitle,
          textAlign: TextAlign.center,
          style: context.textTheme.bodyLarge?.copyWith(
            color: cs.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

bool _shortLandscape(Size screen) =>
    screen.height < 1000 && screen.width > screen.height;

/// On iOS, a local address that cannot be reached is most often Local
/// Network permission turned off for Kuchie, while Safari still opens it.
String Function(BuildContext)? localNetworkBlockedHint(String input) {
  if (!Platform.isIOS) return null;
  final url = Uri.tryParse(input.contains('://') ? input : 'http://$input');
  final host = url?.host ?? '';
  if (host.isEmpty || !isLocalNetworkHost(host)) return null;
  return (context) =>
      '${context.l10n.onboardingNotReached}\n\n'
      '${context.l10n.onboardingLocalNetworkHint}';
}
