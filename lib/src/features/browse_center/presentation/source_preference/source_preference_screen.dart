// Copyright (c) 2023 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../graphql/__generated__/schema.graphql.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/misc/app_utils.dart';
import '../../../../utils/misc/toast/toast.dart';
import '../../../../widgets/desktop/desktop_top_bar.dart';
import '../../../../widgets/emoticons.dart';
import '../../../../widgets/ios/ios_settings_group_scope.dart';
import '../../../../widgets/ios/scroll_under_scaffold.dart';
import '../../../../widgets/shell/detail_navigation_shell_screen.dart';
import '../../../local_collection/data/local_library_bridge.dart';
import '../../../settings/widgets/settings_group_card/settings_group_card.dart';
import '../../data/source_repository/source_repository.dart';
import '../../domain/source_preference/source_preference.dart';
import '../source_manga_list/controller/source_manga_controller.dart';
import 'controller/source_preference_controller.dart';
import 'widgets/source_preference_to_widget.dart';

class SourcePreferenceScreen extends HookConsumerWidget {
  const SourcePreferenceScreen({super.key, required this.sourceId});

  final String sourceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(modeAccessProvider);
    const manage = Enum$UserPermission.MANAGE_SOURCE_PREFERENCES;
    final canManage = access.allows(manage);
    final source = ref.watch(sourceProvider(sourceId));
    final preferenceProvider = baseSourcePreferenceListProvider(sourceId);
    final networkPreferences = ref.watch(preferenceProvider);
    final preferences = networkPreferences.value;
    // Changed settings read as chosen while they are being saved.
    final changed = useState<Map<int, SourcePreference>>(const {});
    final saving = useRef(0);
    useEffect(() {
      if (saving.value == 0) changed.value = const {};
      return null;
    }, [preferences]);
    final topBar = showsMergedTopBar(context);
    final title = Text(
      source.value?.displayName ?? "",
      style: context.textTheme.titleLarge,
    );
    Widget row(int index) {
      final sourcePreference = changed.value[index] ?? preferences![index];
      return SourcePreferenceToWidget(
        enabled: canManage,
        key: ValueKey("Source-preference-$index"),
        index: index,
        sourcePreference: sourcePreference,
        onChanged: (value) async {
          // Held on to: the page may be left before the change is saved.
          final changes = ref.read(
            sourcePreferenceChangesProvider(sourceId).notifier,
          );
          final repository = ref.read(sourceRepositoryProvider);
          final toast = ref.read(toastProvider);
          changed.value = {
            ...changed.value,
            index: sourcePreference.changedBy(value),
          };
          saving.value++;
          await AppUtils.guard(
            () => repository.updateSourcePreferenceById(
              sourceId,
              value.copyWith(position: index),
            ),
            toast,
          );
          changes.state++;
          saving.value--;
          if (!context.mounted || saving.value > 0) return;
          try {
            ref.invalidate(preferenceProvider);
            await ref.read(preferenceProvider.future);
          } catch (_) {
            // The page says why the settings didn't load.
          }
          // Saving failed: the setting reads as it was.
          if (context.mounted && saving.value == 0) changed.value = const {};
        },
      );
    }

    // A settings page like the others: one rounded group, scrolling on
    // under the bar.
    final scaffold = ScrollUnderScaffold(
      appBar: topBar
          ? null
          : detailNavigationAppBar(
              context,
              title: Text(source.value?.displayName ?? ""),
            ),
      body: networkPreferences.showUiWhenData(
        context,
        (data) => (data?.isEmpty ?? true)
            // A source without settings says so instead of a blank page.
            ? Emoticons(
                title: context.l10n.noPropFound(
                  context.l10n.settings.toLowerCase(),
                ),
              )
            : Builder(
                builder: (context) => Center(
                  child: ConstrainedBox(
                    constraints: settingsPageConstraints(context),
                    child: ListView(
                      padding: EdgeInsets.fromLTRB(
                        0,
                        MediaQuery.paddingOf(context).top + 8,
                        0,
                        MediaQuery.paddingOf(context).bottom + 16,
                      ),
                      children: [
                        IOSSettingsGroupScope(
                          child: SettingsGroupCard(
                            children: [
                              for (var i = 0; i < data!.length; i++) row(i),
                            ],
                          ),
                        ),
                        if (access.denies(manage))
                          SettingsGroupFooter(
                            context.l10n.accountPermissionDenied,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
        refresh: () => ref.invalidate(preferenceProvider),
      ),
    );
    return titleTopBarSlot(
      topBar: topBar,
      leading: detailNavigationBackButton(context),
      title: title,
      child: scaffold,
    );
  }
}
