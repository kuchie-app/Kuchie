// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/misc/app_utils.dart';
import '../../../../../utils/misc/toast/toast.dart';
import '../../../../../widgets/coming_soon_badge.dart';
import '../../../../../widgets/popup_widgets/confirm_action.dart';
import '../../../data/graphql/__generated__/query.graphql.dart';
import '../../../data/tracker_repository.dart';
import '../../tracker_icon.dart';
import 'login_to_tracker.dart';

class SettingsTrackerTile extends ConsumerWidget {
  const SettingsTrackerTile({super.key, required this.tracker});

  final Fragment$TrackerDto tracker;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListTile(
      leading: TrackerIcon(tracker.icon, size: 40),
      title: Text(tracker.name),
      subtitle: tracker.isLoggedIn && tracker.isTokenExpired
          ? Text(
              context.l10n.reLogin,
              style: TextStyle(color: context.theme.colorScheme.error),
            )
          : null,
      trailing: TextButton(
        onPressed: () async {
          if (tracker.isLoggedIn) {
            if (!await confirmAction(
              context,
              title: context.l10n.logOut,
              message: context.l10n.confirmTrackerLogoutMessage,
              action: context.l10n.logOut,
            )) {
              return;
            }
            await AppUtils.guard(
              () => ref.read(trackerRepositoryProvider).logout(tracker.id),
              ref.read(toastProvider),
            );
            if (context.mounted) ref.invalidate(trackersProvider);
          } else {
            await loginToTracker(ref, tracker);
          }
        },
        child: Text(
          tracker.isLoggedIn ? context.l10n.logOut : context.l10n.logIn,
        ),
      ),
    );
  }
}

/// A tracker Kuchie will offer soon: shown, not usable.
class ComingSoonTrackerTile extends StatelessWidget {
  const ComingSoonTrackerTile({
    super.key,
    required this.name,
    required this.icon,
  });

  final String name;
  final String icon;

  @override
  Widget build(BuildContext context) => ListTile(
    enabled: false,
    leading: Opacity(opacity: 0.5, child: TrackerIcon(icon, size: 40)),
    title: Text(name),
    trailing: const ComingSoonBadge(),
  );
}
