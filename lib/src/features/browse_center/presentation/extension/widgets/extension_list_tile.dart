// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../graphql/__generated__/schema.graphql.dart';
import '../../../../../l10n/shown_names.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/misc/app_utils.dart';
import '../../../../../utils/misc/toast/toast.dart';
import '../../../../../utils/motion/reduce_motion.dart';
import '../../../../../widgets/ios/apple_glass_popup_button.dart';
import '../../../../../widgets/popup_widgets/confirm_action.dart';
import '../../../../../widgets/server_image.dart';
import '../../../../account/data/account_providers.dart';
import '../../../../local_collection/data/local_library_bridge.dart';
import '../../../../local_collection/presentation/local_ui.dart';
import '../../../../manga_book/presentation/manga_details/widgets/chapter_context_menu.dart';
import '../../../domain/content_rating.dart';
import '../../../domain/extension/extension_model.dart';
import '../controller/extension_actions.dart';
import 'extension_catalog_tile.dart';
import 'extension_context_menu.dart';
import 'extension_info_dialog.dart';

class ExtensionListTile extends HookConsumerWidget {
  const ExtensionListTile({super.key, required this.extension});

  final Extension extension;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final runningAction = useState<String?>(null);
    final access = ref.watch(settledAccountAccessProvider);
    final language = browseGroupName(
      context.l10n,
      extension.lang.toLowerCase(),
    );
    final permission = extension.isInstalled.ifNull()
        ? Enum$UserPermission.UNINSTALL_EXTENSIONS
        : Enum$UserPermission.INSTALL_EXTENSIONS;
    return ExtensionCatalogTile(
      name: extension.name,
      language: language,
      version: extension.versionName,
      restricted: isNsfwFromWarning(extension.contentWarning),
      permissionLabel: access.allows(permission)
          ? null
          : context.l10n.accountPermissionDenied,
      onTap: () => openExtensionInfo(context, pkgName: extension.pkgName),
      icon: ServerImageWithCpi(
        url: extension.iconUrl,
        outerSize: const Size.square(48),
        innerSize: const Size.square(24),
        isLoading:
            runningAction.value != null ||
            ref.watch(
              extensionBulkUpdateProgressProvider.select(
                (bulk) => bulk.current == extension.pkgName,
              ),
            ),
      ),
      trailing: ExtensionListTileTailing(
        extension: extension,
        runningAction: runningAction,
        ref: ref,
      ),
    );
  }
}

/// What Update all is doing with [pkgName], or null when it is not in the run.
String? bulkUpdateLabel(
  BuildContext context,
  ExtensionBulkUpdate bulk,
  String pkgName,
) {
  if (bulk.current == pkgName) return context.l10n.updating;
  if (bulk.waiting.contains(pkgName)) return context.l10n.queued;
  if (bulk.done.contains(pkgName)) {
    return localText(context, 'Updated', 'Diperbarui');
  }
  return null;
}

class ExtensionListTileTailing extends StatelessWidget {
  const ExtensionListTileTailing({
    super.key,
    required this.extension,
    required this.runningAction,
    required this.ref,
  });

  final Extension extension;

  final ValueNotifier<String?> runningAction;
  final WidgetRef ref;

  Future<void> _run(
    String label,
    Future<void> Function(ExtensionActions actions) action,
  ) async {
    try {
      if (label == ref.context.l10n.uninstalling) {
        final context = ref.context;
        if (!await confirmAction(
              context,
              title: context.l10n.uninstall,
              message: extensionUninstallMessage(
                context,
                context.l10n.confirmUninstallMessage,
              ),
              action: context.l10n.uninstall,
            ) ||
            !context.mounted) {
          return;
        }
      }
      runningAction.value = label;
      await AppUtils.guard(
        () => action(ref.read(extensionActionsProvider)),
        ref.read(toastProvider),
      );
      runningAction.value = null;
    } catch (_) {
      // Refreshing can dispose this tile before the action completes.
    }
  }

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(settledAccountAccessProvider);
    final canInstall = access.allows(Enum$UserPermission.INSTALL_EXTENSIONS);
    final canUninstall = access.allows(
      Enum$UserPermission.UNINSTALL_EXTENSIONS,
    );
    // Update all names this row's state while it runs: queued, updating or
    // updated. The row's own buttons wait for it.
    final bulk = ref.watch(extensionBulkUpdateProgressProvider);
    final running =
        runningAction.value ??
        bulkUpdateLabel(context, bulk, extension.pkgName);
    final desktop = context.usesDesktopShell;
    if (extension.isObsolete.ifNull()) {
      final button = OutlinedButton(
        onPressed:
            extension.isInstalled.ifNull() && canUninstall && running == null
            ? () => _run(
                context.l10n.uninstalling,
                (actions) => actions.uninstall(extension.pkgName),
              )
            : null,
        child: Text(
          context.l10n.obsolete,
          style: TextStyle(color: context.colorScheme.error),
        ),
      );
      if (!desktop) return button;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          button,
          _DesktopMoreButton(extension: extension, ref: ref),
        ],
      );
    }
    if (!extension.isInstalled.ifNull()) {
      final installButton = TextButton(
        onPressed: canInstall && running == null
            ? () => _run(context.l10n.installing, (actions) async {
                if (extension.pkgName.isBlank) {
                  throw context.l10n.errorExtension;
                }
                await actions.install(
                  extension.pkgName,
                  languageCode: extension.language?.code,
                );
              })
            : null,
        child: Text(running ?? context.l10n.install),
      );
      if (!desktop) return installButton;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          installButton,
          _DesktopMoreButton(extension: extension, ref: ref),
        ],
      );
    }
    final hasUpdate = extension.hasUpdate.ifNull();
    final actionButton = TextButton(
      onPressed: (hasUpdate || canUninstall) && running == null
          ? () => _run(
              hasUpdate ? context.l10n.updating : context.l10n.uninstalling,
              (actions) async {
                if (extension.pkgName.isBlank) {
                  throw context.l10n.errorExtension;
                }
                if (hasUpdate) {
                  await actions.update(extension.pkgName);
                } else {
                  await actions.uninstall(extension.pkgName);
                }
              },
            )
          : null,
      child: Text(
        running ?? (hasUpdate ? context.l10n.update : context.l10n.uninstall),
      ),
    );
    if (desktop) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          actionButton,
          _DesktopMoreButton(extension: extension, ref: ref),
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        actionButton,
        // A third control squeezes the extension name off a phone screen.
        if (hasUpdate)
          AppleGlassPopupButton<VoidCallback>(
            icon: const Icon(FluentIcons.more_vertical_24_regular),
            enabled: canUninstall && running == null,
            onSelected: (selected) => selected(),
            itemBuilder: (context) => [
              PopupMenuItem(
                enabled: canInstall && canUninstall,
                value: _reinstall(context),
                child: ChapterMenuRow(
                  icon: FluentIcons.arrow_clockwise_24_regular,
                  label: context.l10n.reinstall,
                ),
              ),
              PopupMenuItem(
                value: () => _run(
                  context.l10n.uninstalling,
                  (actions) => actions.uninstall(extension.pkgName),
                ),
                child: ChapterMenuRow(
                  icon: FluentIcons.delete_24_regular,
                  label: context.l10n.uninstall,
                ),
              ),
            ],
            popUpAnimationStyle: context.motionStyle,
          )
        else
          IconButton(
            tooltip: canInstall && canUninstall
                ? context.l10n.reinstall
                : context.l10n.accountPermissionDenied,
            icon: const Icon(FluentIcons.arrow_clockwise_24_regular),
            onPressed: canInstall && canUninstall && running == null
                ? _reinstall(context)
                : null,
          ),
      ],
    );
  }

  VoidCallback _reinstall(BuildContext context) =>
      () => _run(
        context.l10n.reinstalling,
        (actions) => actions.reinstall(
          extension.pkgName,
          languageCode: extension.language?.code,
        ),
      );
}

/// The extension's actions on its info page: icon buttons beside its name,
/// left to right install or update, reinstall and uninstall, with the same
/// confirmations as the list's buttons. A running action shows a spinner.
class ExtensionInfoActions extends ExtensionListTileTailing {
  const ExtensionInfoActions({
    super.key,
    required super.extension,
    required super.runningAction,
    required super.ref,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colorScheme;
    final access = ref.watch(settledAccountAccessProvider);
    final canInstall = access.allows(Enum$UserPermission.INSTALL_EXTENSIONS);
    final canUninstall = access.allows(
      Enum$UserPermission.UNINSTALL_EXTENSIONS,
    );
    final bulk = ref.watch(extensionBulkUpdateProgressProvider);
    final running =
        runningAction.value ??
        bulkUpdateLabel(context, bulk, extension.pkgName);
    if (running != null) {
      return Tooltip(
        message: running,
        child: const Padding(
          padding: EdgeInsets.all(12),
          child: SizedBox.square(
            dimension: 22,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
        ),
      );
    }
    final installed = extension.isInstalled.ifNull();
    final obsolete = extension.isObsolete.ifNull();
    final hasUpdate = installed && !obsolete && extension.hasUpdate.ifNull();
    Widget button({
      required IconData icon,
      required String tooltip,
      required bool allowed,
      required VoidCallback onPressed,
      Color? color,
    }) => IconButton(
      tooltip: allowed ? tooltip : l10n.accountPermissionDenied,
      icon: Icon(icon, color: allowed ? color : null),
      onPressed: allowed ? onPressed : null,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!installed)
          button(
            icon: FluentIcons.arrow_download_24_regular,
            tooltip: l10n.install,
            allowed: canInstall && extension.pkgName.isNotBlank,
            color: colors.primary,
            onPressed: () => _run(
              l10n.installing,
              (actions) => actions.install(
                extension.pkgName,
                languageCode: extension.language?.code,
              ),
            ),
          ),
        if (hasUpdate)
          button(
            icon: FluentIcons.arrow_circle_up_24_regular,
            tooltip: l10n.update,
            allowed: canInstall,
            color: colors.primary,
            onPressed: () => _run(
              l10n.updating,
              (actions) => actions.update(extension.pkgName),
            ),
          ),
        if (installed && !obsolete)
          button(
            icon: FluentIcons.arrow_clockwise_24_regular,
            tooltip: l10n.reinstall,
            allowed: canInstall && canUninstall,
            color: colors.primary,
            onPressed: _reinstall(context),
          ),
        if (installed)
          button(
            icon: FluentIcons.delete_24_regular,
            tooltip: obsolete
                ? '${l10n.uninstall} · ${l10n.obsolete}'
                : l10n.uninstall,
            allowed: canUninstall,
            color: colors.error,
            onPressed: () => _run(
              l10n.uninstalling,
              (actions) => actions.uninstall(extension.pkgName),
            ),
          ),
      ],
    );
  }
}

class _DesktopMoreButton extends StatelessWidget {
  const _DesktopMoreButton({required this.extension, required this.ref});

  final Extension extension;
  final WidgetRef ref;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: context.l10n.more,
      icon: const Icon(FluentIcons.more_vertical_24_regular),
      onPressed: () {
        final box = context.findRenderObject() as RenderBox?;
        if (box == null) return;
        showExtensionContextMenu(
          context: context,
          ref: ref,
          position: menuAnchorForRect(
            context,
            box.localToGlobal(Offset.zero) & box.size,
          ),
          extension: extension,
        );
      },
    );
  }
}
