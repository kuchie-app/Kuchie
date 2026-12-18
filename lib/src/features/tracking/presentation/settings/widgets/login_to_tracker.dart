// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/launch_url_in_web.dart';
import '../../../../../utils/misc/toast/toast.dart';
import '../../../../../widgets/app_bottom_sheet.dart';
import '../../../../../widgets/desktop/desktop_top_bar.dart';
import '../../../../settings/presentation/settings/settings_pane_scope.dart';
import '../../../data/graphql/__generated__/query.graphql.dart';
import '../../../data/local/local_tracker_repository.dart';
import '../../../data/local/web_sign_in.dart';
import '../../../data/tracker_oauth.dart';
import '../../../data/tracker_repository.dart';
import '../../login/tracker_credentials_sheet.dart';

bool get _signInSheet => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

/// OAuth completes asynchronously through the callback listener; credentials invalidate trackers on success.
Future<void> loginToTracker(WidgetRef ref, Fragment$TrackerDto tracker) async {
  final context = ref.context;
  if (!context.mounted) return;

  final toast = ref.read(toastProvider);
  final repo = ref.read(trackerRepositoryProvider);

  // Kuchie's own trackers: the tracker's sign-in page in iOS's sheet, the
  // token kept here. Password trackers use the form below.
  if (repo is LocalTrackerRepository && !repo.usesPassword(tracker.id)) {
    try {
      if (!await repo.signIn(tracker.id, openWebSignIn)) return;
      ref.invalidate(trackersProvider);
      if (context.mounted) {
        toast?.show(context.l10n.trackerLoginSuccess(tracker.name));
      }
    } catch (e) {
      toast?.showError(e.toString());
    }
    return;
  }

  if (tracker.authUrl != null) {
    final oauth = ref.read(trackerOAuthProvider);
    // On iOS the sign-in opens in the app's own sign-in sheet, as in Local
    // mode; the kuchie:// address it ends on closes the sheet and comes
    // back here instead of through the system.
    Uri? back;
    final outcome = await oauth.begin(
      authUrl: tracker.authUrl!,
      trackerId: tracker.id,
      trackerName: tracker.name,
      launch: (url) async {
        if (!context.mounted) {
          throw StateError('Tracker sign-in cancelled');
        }
        if (_signInSheet) {
          try {
            back = await openWebSignIn(Uri.parse(url));
            return;
          } on PlatformException {
            // The sheet could not open: the browser still works.
          }
          if (!context.mounted) {
            throw StateError('Tracker sign-in cancelled');
          }
        }
        await launchUrlExternally(
          context,
          url,
          toast,
          context.l10n.trackerOAuthBrowserFallback,
        );
      },
    );
    if (outcome == TrackerOAuthBeginOutcome.started && back != null) {
      final result = await oauth.handleCallback(back!);
      if (!context.mounted) return;
      switch (result) {
        case TrackerOAuthOutcome.rejected || TrackerOAuthOutcome.ignored:
          toast?.showError(context.l10n.trackerOAuthLinkInvalid);
        case TrackerOAuthOutcome.failed:
          toast?.showError(context.l10n.errorSomethingWentWrong);
        case TrackerOAuthOutcome.succeeded:
          toast?.show(context.l10n.trackerLoginSuccess(tracker.name));
      }
      return;
    }
    if (!context.mounted ||
        outcome == TrackerOAuthBeginOutcome.started ||
        outcome == TrackerOAuthBeginOutcome.superseded) {
      return;
    }
    toast?.showError(switch (outcome) {
      TrackerOAuthBeginOutcome.saveFailed =>
        context.l10n.trackerOAuthSaveFailed,
      TrackerOAuthBeginOutcome.invalidSession =>
        context.l10n.trackerOAuthLinkInvalid,
      _ => context.l10n.errorSomethingWentWrong,
    });
  } else {
    final pane = SettingsPaneScope.maybeOf(context);
    Widget credentials(BuildContext ctx) => TrackerCredentialsSheet(
      trackerName: tracker.name,
      showTitle: false,
      onSubmit: (username, password) async {
        Navigator.of(ctx).pop();
        try {
          await repo.loginCredentials(
            trackerId: tracker.id,
            username: username,
            password: password,
          );
          if (context.mounted) {
            ref.invalidate(trackersProvider);
            toast?.show(context.l10n.trackerLoginSuccess(tracker.name));
          }
        } catch (e) {
          toast?.showError(e.toString());
        }
      },
    );
    if (pane != null) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (ctx) => SettingsPaneScope(
            nested: true,
            width: pane.width,
            onClose: pane.onClose,
            onBack: () => Navigator.of(ctx).pop(),
            child: Builder(
              builder: (ctx) => titleTopBarSlot(
                topBar: true,
                leading: const BackButton(),
                title: Text(tracker.name),
                child: Scaffold(
                  body: SingleChildScrollView(
                    padding: settingsPagePadding(ctx),
                    child: credentials(ctx),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    } else {
      await showAppBottomSheet<void>(
        context: context,
        builder: (ctx) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppSheetHeader(title: tracker.name),
            Flexible(child: SingleChildScrollView(child: credentials(ctx))),
          ],
        ),
      );
    }
  }
}
