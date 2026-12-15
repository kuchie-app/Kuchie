// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/language_list.dart';
import '../../../../../../global_providers/global_providers.dart';
import '../../../../../../l10n/generated/app_localizations.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/motion/reduce_motion.dart';
import '../../../../../../widgets/ios/ios_settings_group_scope.dart';
import '../../../../../../widgets/popup_widgets/radio_list_popup.dart';
import '../../../../widgets/settings_group_card/settings_group_card.dart';

class AppLanguageTile extends ConsumerWidget implements SettingsTintedRow {
  const AppLanguageTile({super.key, this.tint});

  /// iOS Settings' coloured tile, on pages whose rows all open something.
  @override
  final Color? tint;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void open() => showDialog(
      context: context,
      builder: (context) => RadioListPopup<Locale>(
        title: context.l10n.appLanguage,
        optionList: AppLocalizations.supportedLocales,
        value: context.currentLocale,
        onChange: (locale) {
          ref.read(l10nProvider.notifier).update(locale);
          Navigator.pop(context);
        },
        getOptionTitle: getLanguageNameFormLocale,
        getOptionSubtitle: getLanguageNameInEnFormLocale,
      ),
      animationStyle: context.motionStyle,
    );
    final language = getLanguageNameFormLocale(context.currentLocale);
    if (IOSSettingsGroupScope.of(context)) {
      return SettingsGroupRow(
        icon: FluentIcons.local_language_24_filled,
        tint: tint,
        title: context.l10n.appLanguage,
        value: language,
        onTap: open,
      );
    }
    return ListTile(
      leading: settingsLeading(
        context,
        Icon(FluentIcons.local_language_24_regular),
      ),
      title: Text(context.l10n.appLanguage),
      subtitle: Text(language),
      onTap: open,
    );
  }
}
