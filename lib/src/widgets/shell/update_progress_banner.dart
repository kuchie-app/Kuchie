// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/auth/data/auth_credentials_store.dart';
import '../../features/manga_book/data/updates/updates_repository.dart';
import '../../features/manga_book/domain/update_status/update_status_model.dart';
import '../../features/notifications/controller/notifications_controller.dart';
import '../../features/notifications/data/local_notification_service.dart';
import '../../features/notifications/data/notification_state_store.dart';
import '../../features/settings/presentation/library/widgets/show_update_progress_banner/show_update_progress_banner.dart';
import '../../global_providers/global_providers.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../utils/extensions/custom_extensions.dart';
import '../../utils/motion/reduce_motion.dart';
import '../newest_switcher_layout.dart';
import 'update_banner_state.dart';

/// Lays [pill] over the bottom of [child], centred just above the tab bar.
/// Under the glass dock the page's bottom inset covers the bar with room to
/// spare, so the pill sits 12 into it; elsewhere it floats 8 above the edge.
class UpdatePillOverlay extends StatelessWidget {
  const UpdatePillOverlay({
    super.key,
    required this.child,
    this.pill = const UpdateProgressBanner(),
  });

  final Widget child;
  final Widget pill;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(child: child),
      Positioned(
        left: 16,
        right: 16,
        bottom: max(8, MediaQuery.paddingOf(context).bottom - 12),
        child: Center(child: pill),
      ),
    ],
  );
}

/// The library update pill above the tab bar. Both running edges are
/// debounced 1000 ms, hiding runs shorter than that window.
class UpdateProgressBanner extends HookConsumerWidget {
  const UpdateProgressBanner({super.key});

  static const _debounce = Duration(milliseconds: 1000);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showPref = ref.watch(showUpdateProgressBannerProvider).ifNull(true);

    final runSocket = ref.watch(updateRunningSocketProvider);
    final runFallback = ref.watch(
      updateProgressSummaryProvider.select(
        (progress) => progress.whenData((value) => value?.isRunning),
      ),
    );
    // After a socket error, use a fresh one-shot read rather than its frozen frame.
    final effectiveRun = runSocket.hasError ? runFallback : runSocket;

    final l10n = context.l10n;
    ref.listen(updateRunningSocketProvider, (previous, next) {
      if (next.hasError && !(previous?.hasError ?? false)) {
        ref.invalidate(updateProgressSummaryProvider);
      }
      final running = next.value;
      if (running != null) {
        ref.read(updateOptimisticProvider.notifier).onRealRunning(running);
      }
      if ((previous?.value ?? false) && running == false) {
        _notifyUpdateErrors(ref, l10n);
      }
    });
    // Refresh fallback state on resume; backgrounded snapshots may be stale.
    useOnAppLifecycleStateChange((previous, current) {
      if (current == AppLifecycleState.resumed) {
        ref.invalidate(updateProgressSummaryProvider);
      }
    });

    final rawRunning = effectiveRun.value ?? false;

    final debouncedRunning = useState(false);
    final timer = useRef<Timer?>(null);
    useEffect(() {
      timer.value?.cancel();
      // Cancel the local timer: a newer effect may already have replaced timer.value.
      final t = Timer(_debounce, () {
        debouncedRunning.value = rawRunning;
      });
      timer.value = t;
      return t.cancel;
    }, [rawRunning]);

    // Fold visibility preference in here so hiding mid-update still restores shell insets.
    final armed = ref.watch(updateOptimisticProvider);
    final visible = showPref && (debouncedRunning.value || armed);

    // Publish visibility after the frame; provider writes during build are disallowed.
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        ref.read(updateBannerVisibleProvider.notifier).set(visible);
      });
      return null;
    }, [visible]);

    // Counts are unavailable until the real run starts; the optimistic phase is indeterminate.
    UpdateProgressDto? status;
    if (visible && debouncedRunning.value) {
      final socket = ref.watch(updateProgressSocketProvider);
      final fallback = ref.watch(updateProgressSummaryProvider);
      status = (socket.value?.total.isGreaterThan(0)).ifNull()
          ? socket.value
          : fallback.value;
    }

    // A small pill floating above the tab bar, out of the way of the title
    // and the page; taps go through to what is under it.
    final scheme = context.theme.colorScheme;
    final pill = !visible
        ? const SizedBox.shrink()
        : IgnorePointer(
            child: Material(
              color: scheme.inverseSurface,
              shape: const StadiumBorder(),
              elevation: 3,
              shadowColor: scheme.shadow.withValues(alpha: 0.54),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 8,
                  horizontal: 14,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: scheme.onInverseSurface,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        _label(context, status),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: scheme.onInverseSurface,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
    if (context.reduceMotion) return pill;
    return AnimatedSwitcher(
      layoutBuilder: newestSwitcherLayout,
      duration: const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, .4),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      child: KeyedSubtree(key: ValueKey(visible), child: pill),
    );
  }

  String _label(BuildContext context, UpdateProgressDto? status) {
    final total = status?.total ?? 0;
    if (total <= 0) return context.l10n.updatingLibrary;
    final checked = status?.updateChecked ?? 0;
    final percent = (checked / total * 100).floor().clamp(0, 100);
    return context.l10n.updatingLibraryProgress(percent, checked, total);
  }
}

/// Best-effort Android notification of failures in a foreground-observed server update.
Future<void> _notifyUpdateErrors(WidgetRef ref, AppLocalizations l10n) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  try {
    final session = ref
        .read(authCredentialsStoreProvider.notifier)
        .captureSession();
    final config = NotificationStateStore(
      ref.read(sharedPreferencesProvider),
    ).readConfig();
    if (config == null) return;
    final payload = NotificationPayload.updateErrors(
      requiresSession: true,
      identityEpoch: config.identityEpoch,
      catalogServerId: config.catalogServerId,
      sessionFingerprint: config.sessionFingerprint,
    );
    bool current() =>
        ref.context.mounted &&
        session() &&
        ref.read(notificationsControllerProvider).acceptsNotification(payload);
    if (!current()) return;
    final failed =
        await ref.read(updatesRepositoryProvider).failedUpdateCount() ?? 0;
    if (!current()) return;
    if (failed == 0) return;
    final service = LocalNotificationService();
    await service.init();
    if (!current()) return;
    await service.showLibraryUpdateError(
      l10n.notificationLibraryErrorTitle,
      l10n.notificationLibraryErrorBody(failed),
      identityEpoch: config.identityEpoch,
      catalogServerId: config.catalogServerId,
      sessionFingerprint: config.sessionFingerprint,
    );
  } catch (_) {}
}
