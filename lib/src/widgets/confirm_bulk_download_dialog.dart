// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:material_ui/material_ui.dart';

import '../features/local_collection/presentation/local_ui.dart';
import '../utils/extensions/custom_extensions.dart';
import 'popup_widgets/app_dialog.dart';

const int kBulkDownloadConfirmThreshold = 20;

/// Whether the reader agrees to download [what], such as "3 series". [note]
/// says which of their chapters.
Future<bool> confirmBulkDownload(
  BuildContext context, {
  required String what,
  required bool toDevice,
  String? note,
}) async =>
    await showAppDialog<bool>(
      context: context,
      builder: (ctx) {
        final where = toDevice
            ? localText(
                ctx,
                'Download to this device',
                'Unduh ke perangkat ini',
              )
            : ctx.l10n.downloadToServer;
        return AppDialogPanel(
          title: '$where: $what',
          content: note == null ? null : Text(note),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(ctx.l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(ctx.l10n.download),
            ),
          ],
        );
      },
    ) ??
    false;
