// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../graphql/__generated__/schema.graphql.dart';
import '../../../../../routes/router_config.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/misc/app_utils.dart';
import '../../../../../utils/misc/toast/toast.dart';
import '../../../../../widgets/ios/apple_glass_toolbar.dart';
import '../../../../account/data/account_providers.dart';
import '../../../../local_collection/data/local_library_bridge.dart';
import '../../../../local_collection/presentation/local_ui.dart';
import '../controller/extension_actions.dart';

/// The one button of Browse's Extensions: where extensions come from.
class InstallExtensionFile extends ConsumerWidget {
  const InstallExtensionFile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final action = installExtensionAction(context, ref);
    return AppleGlassToolbarButton(
      id: action.id,
      symbol: action.symbol,
      label: action.label,
      fallbackIcon: action.fallbackIcon,
      onPressed: null,
      menu: action.menu,
    );
  }
}

Future<void> _extensionFilePicker(WidgetRef ref, BuildContext context) async {
  final toast = ref.read(toastProvider);
  final file = await FilePicker.pickFile(
    type: FileType.custom,
    allowedExtensions: ['apk'],
  );
  if (!context.mounted || file == null) return;
  toast?.show(context.l10n.installingExtension);
  unawaited(
    AppUtils.guard(() async {
      try {
        await ref
            .read(extensionActionsProvider)
            .installFile(context, file: file);
      } catch (error) {
        // Local mode checks the file on this device and says what is wrong.
        if (!context.mounted || !ref.read(localLibraryActiveProvider)) rethrow;
        throw localErrorMessage(context, error);
      }
      if (context.mounted) {
        toast?.show(context.l10n.extensionInstalled, instantShow: true);
      }
    }, toast),
  );
}

/// The add-extension button with its menu, for a joined glass toolbar.
AppleGlassToolbarAction installExtensionAction(
  BuildContext context,
  WidgetRef ref,
) {
  final allowed = ref
      .watch(settledAccountAccessProvider)
      .allows(Enum$UserPermission.INSTALL_EXTERNAL_EXTENSIONS);
  return AppleGlassToolbarAction(
    id: 'install-extension',
    symbol: 'plus',
    label: context.l10n.extensions,
    fallbackIcon: FluentIcons.add_24_regular,
    onPressed: null,
    menu: [
      AppleGlassToolbarMenuItem(
        id: 'extension-stores',
        title: context.l10n.extensionStores,
        symbol: 'puzzlepiece.extension',
        fallbackIcon: FluentIcons.puzzle_piece_24_regular,
        onSelected: () => const ExtensionStoreRoute().push(context),
      ),
      AppleGlassToolbarMenuItem(
        id: 'install-extension-file',
        title: localText(context, 'Install extension', 'Pasang ekstensi'),
        symbol: 'square.and.arrow.down',
        fallbackIcon: FluentIcons.arrow_download_24_regular,
        onSelected: allowed ? () => _extensionFilePicker(ref, context) : null,
      ),
    ],
  );
}
