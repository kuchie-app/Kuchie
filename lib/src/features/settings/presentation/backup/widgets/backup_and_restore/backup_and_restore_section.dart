import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/endpoints.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/launch_url_in_web.dart';
import '../../../../../../utils/misc/file_picker_utils.dart';
import '../../../../../../utils/misc/toast/toast.dart';
import '../../../../../../utils/motion/reduce_motion.dart';
import '../../../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../../../../widgets/server_image.dart';
import '../../../../../local_collection/presentation/local_ui.dart';
import '../../../../data/backup/backup_settings_repository.dart';
import '../../../../domain/settings/settings.dart';
import '../backup_flags/backup_flags_dialog.dart';
import '../mihon_backup/mihon_backup_section.dart';
import 'widgets/backup_missing_dialog.dart';
import 'widgets/restore_status_progress.dart';

class BackupAndRestoreSection extends HookConsumerWidget {
  const BackupAndRestoreSection({super.key});

  /// The message to show once the file is saved, or null.
  Future<String?> createBackupFile(WidgetRef ref, BuildContext context) async {
    final flags = await showBackupFlagsDialog(
      context,
      title: context.l10n.createBackupTitle,
    );
    if (flags == null || !context.mounted) return null;
    final toast = ref.read(toastProvider);
    final backupUrl = await AsyncValue.guard(
      () => ref.read(backupSettingsRepositoryProvider).createBackup(flags),
    );
    if (!context.mounted) return null;
    if (backupUrl.hasError || backupUrl.value.isBlank) {
      toast?.showError(
        backupUrl.error?.toString() ?? context.l10n.errorBackupCreate,
      );
      return null;
    }
    final request = serverImageRequest(ref, backupUrl.value!);
    if (kIsWeb) {
      await launchUrlExternally(context, request.fetchUrl, toast);
      return null;
    }
    // Fetched here and not by the browser, which lacks the server's sign-in
    // and custom headers.
    final uri = Uri.parse(request.fetchUrl);
    final file = await AsyncValue.guard(() async {
      final response = await http
          .get(uri, headers: request.headers)
          .timeout(Endpoints.receiveTimeout);
      if (response.statusCode != 200) {
        throw http.ClientException('HTTP ${response.statusCode}');
      }
      return response.bodyBytes;
    });
    if (!context.mounted) return null;
    if (file.hasError) {
      toast?.showError(context.l10n.errorBackupCreate);
      return null;
    }
    final saved = await FilePicker.saveFile(
      fileName: uri.pathSegments.last,
      bytes: file.value!,
    );
    if (saved == null || !context.mounted) return null;
    return localText(context, 'Backup saved', 'Cadangan disimpan');
  }

  Future<PlatformFile?> getBackupFile(
    BuildContext context,
    Toast? toast,
  ) async {
    final asyncPickedFile = await AsyncValue.guard(
      () => FilePickerUtils.pickFile(
        context: context,
        extensions: ['gz', 'tachibk'],
      ),
    );
    if (!context.mounted) {
      return null;
    }
    if (asyncPickedFile.hasError) {
      toast?.showError(
        asyncPickedFile.error?.toString() ?? context.l10n.errorFilePick,
      );
      return null;
    }
    return asyncPickedFile.value;
  }

  Future<String?> backupFilePicker(WidgetRef ref, BuildContext context) async {
    Toast? toast = ref.read(toastProvider);

    final pickedFile = await getBackupFile(context, toast);
    if (pickedFile == null) return null;

    final asyncBackupFile = await AsyncValue.guard(
      () => FilePickerUtils.convertToMultipartFile(pickedFile, "backup"),
    );

    if (asyncBackupFile.hasError || asyncBackupFile.value == null) {
      // Return even when unmounted; mounted only gates the toast.
      if (context.mounted) asyncBackupFile.showToastOnError(toast);
      return null;
    }

    final backupFile = asyncBackupFile.value!;
    if (context.mounted) toast?.show(context.l10n.validating);

    final validateResult = await AsyncValue.guard(
      () =>
          ref.read(backupSettingsRepositoryProvider).validateBackup(backupFile),
    );

    if (validateResult.hasError) {
      if (context.mounted) validateResult.showToastOnError(toast);
      return null;
    }

    String? backupId;
    bool restoreBackup = true;
    if (validateResult.value.isNotBlank) {
      if (!context.mounted) return null;
      restoreBackup = (await showDialog<bool>(
        context: context,
        builder: (context) =>
            BackupMissingDialog(backupMissing: validateResult.value!),
        animationStyle: context.motionStyle,
      )).ifNull();
    }

    if (restoreBackup) {
      if (!context.mounted) return null;
      final flags = await showBackupFlagsDialog(
        context,
        title: context.l10n.restoreBackupTitle,
      );
      if (flags == null || !context.mounted) return null;
      final asyncBackupFile = await AsyncValue.guard(
        () => FilePickerUtils.convertToMultipartFile(pickedFile, "backup"),
      );

      if (asyncBackupFile.hasError || asyncBackupFile.value == null) {
        if (context.mounted) asyncBackupFile.showToastOnError(toast);
        return null;
      }
      final backupResponse = (await AsyncValue.guard(
        () => ref
            .read(backupSettingsRepositoryProvider)
            .restoreBackup(asyncBackupFile.value!, flags),
      ));

      if (backupResponse.hasError) {
        toast?.showError(backupResponse.error.toString());
      } else {
        if (backupResponse.hasValue) {
          backupId = backupResponse.value;
        }
        if (context.mounted) {
          toast?.show(context.l10n.restoring, instantShow: true);
        }
      }
    }
    return backupId;
  }

  @override
  Widget build(context, ref) {
    final restoreId = useState<String?>(null);
    final toast = ref.watch(toastProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const DesktopPageLeadingGap(16),
        MihonBackupSection(
          server: true,
          onCreate: (context, _) => createBackupFile(ref, context),
          onImport: (context, _) async {
            final id = await backupFilePicker(ref, context);
            if (id != null) restoreId.value = id;
            return null;
          },
          importTrailing: restoreId.value == null
              ? null
              : RestoreStatusProgress(
                  restoreRequestId: restoreId.value!,
                  onCompleted: (state) {
                    if (state == RestoreState.FAILURE) {
                      toast?.showError(
                        context.l10n.errorBackupRestore,
                        withMicrotask: true,
                      );
                    } else {
                      toast?.show(
                        context.l10n.restored,
                        withMicrotask: true,
                        instantShow: true,
                      );
                    }
                    restoreId.value = null;
                  },
                ),
        ),
      ],
    );
  }
}
