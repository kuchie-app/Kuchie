// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:material_ui/material_ui.dart';

import '../../../utils/extensions/custom_extensions.dart';
import '../../../utils/misc/toast/toast.dart';
import '../../../utils/motion/reduce_motion.dart';
import '../../../widgets/input_popup/widgets/text_field_dialog.dart';
import '../../../widgets/popup_widgets/app_dialog.dart';
import '../data/files/file_kind.dart';
import '../data/files/import_support.dart';
import 'local_ui.dart';

/// Why a file couldn't be imported, in one short sentence.
String importProblemText(BuildContext context, ImportProblem problem) =>
    switch (problem) {
      ImportProblem.damaged => localText(
        context,
        'Damaged or incomplete.',
        'Rusak atau tidak lengkap.',
      ),
      ImportProblem.drm => localText(
        context,
        'Protected by its store (DRM), so Kuchie can’t open it.',
        'Dikunci oleh tokonya (DRM), jadi Kuchie tidak bisa membukanya.',
      ),
      ImportProblem.locked => localText(
        context,
        'Archives with a password aren’t supported.',
        'Arsip dengan kata sandi belum didukung.',
      ),
      ImportProblem.password => localText(
        context,
        'Needs its password to open.',
        'Perlu kata sandi untuk dibuka.',
      ),
      ImportProblem.unsupported => localText(
        context,
        'Kuchie can’t read this format.',
        'Kuchie tidak bisa membaca format ini.',
      ),
      ImportProblem.packing => localText(
        context,
        'Packed in an old way (solid RAR4). Repack it as CBZ.',
        'Dikemas dengan cara lama (RAR4 solid). Kemas ulang menjadi CBZ.',
      ),
      ImportProblem.device => localText(
        context,
        'This device can’t show its pictures.',
        'Perangkat ini tidak bisa menampilkan gambarnya.',
      ),
      ImportProblem.noPages => localText(
        context,
        'No pages found inside.',
        'Tidak ada halaman di dalamnya.',
      ),
      ImportProblem.tooLarge => localText(
        context,
        'Too large to import.',
        'Terlalu besar untuk diimpor.',
      ),
      ImportProblem.storageFull => localText(
        context,
        'Not enough free space.',
        'Ruang penyimpanan tidak cukup.',
      ),
      ImportProblem.failed => localText(
        context,
        'Could not complete the action. Try again.',
        'Tindakan gagal. Silakan coba lagi.',
      ),
    };

/// Says how the import went: a passing notice when all is well, a dialog
/// naming each file that failed otherwise.
Future<void> showImportResult(BuildContext context, ImportResult result) async {
  final done = result.imported.length;
  // A PDF whose password the reader chose not to give needs no message.
  final problems = [
    for (final failure in result.failed)
      if (failure.problem != ImportProblem.password) failure,
  ];
  if (problems.isEmpty) {
    if (done > 0) {
      showAppNotice(localText(context, 'Import complete.', 'Impor selesai.'));
    }
    return;
  }
  final failed = problems.length;
  await showAppDialog<void>(
    context: context,
    builder: (context) => AdaptiveAppAlert(
      scrollable: true,
      title: Text(
        done == 0
            ? localText(context, 'Import failed', 'Impor gagal')
            : localText(
                context,
                'Imported $done, failed $failed',
                'Diimpor $done, gagal $failed',
              ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          for (final (:name, :problem) in problems.take(_shownFailures))
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '$name\n',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  TextSpan(text: importProblemText(context, problem)),
                ],
              ),
            ),
          if (failed > _shownFailures) Text('+${failed - _shownFailures}'),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(MaterialLocalizations.of(context).okButtonLabel),
        ),
      ],
    ),
  );
}

const _shownFailures = 20;

/// Asks for the password of the PDF [name]; null when turned down.
Future<String?> askPdfPassword(
  BuildContext context,
  String name, {
  required bool wrong,
}) => showDialog<String>(
  context: context,
  animationStyle: context.motionStyle,
  builder: (context) => TextFieldDialog(
    title: name,
    description: wrong
        ? localText(
            context,
            'Wrong password. Try again.',
            'Kata sandi salah. Coba lagi.',
          )
        : localText(
            context,
            'This PDF has a password. Enter it to open.',
            'PDF ini berkata sandi. Masukkan untuk membukanya.',
          ),
    hintText: context.l10n.password,
    canObscure: true,
    saveLabel: localText(context, 'Open', 'Buka'),
  ),
);
