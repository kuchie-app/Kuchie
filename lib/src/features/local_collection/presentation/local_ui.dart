import 'dart:async' show TimeoutException;
import 'dart:io' show HttpException, SocketException;

import 'package:material_ui/material_ui.dart';

import '../../../l10n/local_text.dart';
import '../../../utils/device_name.dart';
import '../../../utils/extensions/custom_extensions.dart';
import '../../../utils/misc/toast/toast.dart';
import '../../../widgets/popup_widgets/app_dialog.dart';
import '../data/local_mihon_runtime.dart';
import '../data/local_sources.dart';

/// Says "iPad" instead of "iPhone" on an iPad. Kuchie's own copy (Sync,
/// Local mode) names the device the reader holds.
String localText(BuildContext context, String english, String indonesian) {
  final locale = Localizations.localeOf(context);
  final text = switch (locale.languageCode) {
    'id' => indonesian,
    'en' => english,
    _ => translateLocalText(locale, english, indonesian),
  };
  return deviceText(text);
}

Future<String?> localInput(
  BuildContext context,
  String title,
  String label, {
  String? initial,
}) async {
  var value = initial ?? '';
  return showAppDialog<String>(
    context: context,
    builder: (context) => AppDialogPanel(
      title: title,
      content: TextFormField(
        initialValue: initial,
        autofocus: true,
        decoration: InputDecoration(labelText: label),
        onChanged: (text) => value = text,
        onFieldSubmitted: (text) {
          if (text.trim().isNotEmpty) Navigator.pop(context, text.trim());
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        FilledButton(
          onPressed: () {
            if (value.trim().isNotEmpty) Navigator.pop(context, value.trim());
          },
          child: Text(MaterialLocalizations.of(context).okButtonLabel),
        ),
      ],
    ),
  );
}

Future<bool> localConfirm(
  BuildContext context,
  String title,
  String body,
) async =>
    await showAppDialog<bool>(
      context: context,
      builder: (context) => AppDialogPanel(
        title: title,
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(MaterialLocalizations.of(context).okButtonLabel),
          ),
        ],
      ),
    ) ??
    false;

/// Why a repository or package was refused, in words a reader can act on.
String localSecurityMessage(
  BuildContext context,
  LocalSourceSecurityException error,
) => error.insecureUrl
    ? localText(
        context,
        'Use an HTTPS address without a username, password or # fragment.',
        'Gunakan alamat HTTPS tanpa nama pengguna, kata sandi, atau fragmen #.',
      )
    : localText(
        context,
        'This extension failed a security check and was not installed.',
        'Ekstensi ini gagal pemeriksaan keamanan dan tidak dipasang.',
      );

/// Why [error] happened, in words a reader can act on.
String localErrorMessage(BuildContext context, Object error) => switch (error) {
  LocalSourceSecurityException() => localSecurityMessage(context, error),
  MihonRuntimeUnavailable(missing: true) => localText(
    context,
    'Extensions need the extension runtime, which this build does not include.',
    'Ekstensi butuh runtime ekstensi, yang tidak ada di build ini.',
  ),
  // Startup failed or timed out this time; the next attempt usually works.
  MihonRuntimeUnavailable() => localText(
    context,
    'The extension runtime is still starting or stopped responding. Try again.',
    'Runtime ekstensi masih memulai atau tidak merespons. Coba lagi.',
  ),
  TimeoutException() => localText(
    context,
    'The source took too long to respond. Try again.',
    'Sumber terlalu lama merespons. Coba lagi.',
  ),
  MihonRuntimeException(looksBlocked: true, :final detail) => localText(
    context,
    'The site blocked the request ($detail). Open it in WebView to pass the check, or change the user agent in Settings → Advanced.',
    'Situs memblokir permintaan ($detail). Buka di WebView untuk lolos pemeriksaan, atau ganti user agent di Pengaturan → Lanjutan.',
  ),
  MihonRuntimeException(:final detail?) => localText(
    context,
    'The extension could not complete this request: $detail',
    'Ekstensi gagal memproses permintaan ini: $detail',
  ),
  MihonRuntimeException() => localText(
    context,
    'The extension could not complete this request.',
    'Ekstensi gagal memproses permintaan ini.',
  ),
  SocketException() || HttpException() => localText(
    context,
    'Could not reach the site. Check your connection and try again.',
    'Tidak dapat menghubungi situs. Periksa koneksi lalu coba lagi.',
  ),
  LocalSourceRetiredStoreException(:final storeName) => localText(
    context,
    '$storeName no longer publishes extensions. Remove it and add Keiyoushi '
        'instead.',
    '$storeName sudah tidak menerbitkan ekstensi. Hapus store ini dan '
        'tambahkan Keiyoushi.',
  ),
  FormatException() => localText(
    context,
    'This file or repository is invalid or unsupported.',
    'File atau repositori ini tidak valid atau belum didukung.',
  ),
  StateError(:final message) => _stateMessage(context, message),
  _ => localText(
    context,
    'Could not complete the action. Try again.',
    'Tindakan gagal. Silakan coba lagi.',
  ),
};

/// The states a reader can act on; the others are written for the code.
String _stateMessage(BuildContext context, String message) => switch (message) {
  'The source is unavailable.' || 'This source has no settings.' => localText(
    context,
    'The source is unavailable.',
    'Sumber tidak tersedia.',
  ),
  'Extension is missing or disabled.' ||
  'Extension is not installed.' => localText(
    context,
    'Extension is missing or disabled.',
    'Ekstensi tidak ada atau dinonaktifkan.',
  ),
  'The extension APK is missing. Install it again.' => localText(
    context,
    'The extension APK is missing. Install it again.',
    'APK ekstensi tidak ada. Pasang lagi.',
  ),
  'Refresh the extension list and try again.' ||
  'No store lists this extension.' => localText(
    context,
    'Refresh the extension list and try again.',
    'Muat ulang daftar ekstensi, lalu coba lagi.',
  ),
  'The extension repository was removed.' ||
  'Repository is not saved.' => localText(
    context,
    'The extension repository was removed.',
    'Repositori ekstensi sudah dihapus.',
  ),
  'A newer version is already installed.' ||
  'A changed extension must use a newer version.' => localText(
    context,
    'A newer version is already installed.',
    'Versi yang lebih baru sudah terpasang.',
  ),
  'This ID is already installed from a different source.' => localText(
    context,
    'This extension is already installed from another repository.',
    'Ekstensi ini sudah terpasang dari repositori lain.',
  ),
  'The source changed. Open the manga from its catalog again.' => localText(
    context,
    'The source changed. Open the series from its catalog again.',
    'Sumbernya berubah. Buka lagi seri ini dari katalognya.',
  ),
  'The series is no longer here.' ||
  'The selected series no longer exists.' => localText(
    context,
    'The series is no longer here.',
    'Seri ini sudah tidak ada.',
  ),
  'The chapter is no longer listed.' => localText(
    context,
    'The chapter is no longer listed.',
    'Chapter ini sudah tidak ada di daftar.',
  ),
  'This device has too many local repositories.' ||
  'This device has too many installed extensions.' ||
  'Local extension storage is full.' => localText(
    context,
    'Too many extensions or repositories. Remove some first.',
    'Terlalu banyak ekstensi atau repositori. Hapus sebagian dulu.',
  ),
  'Session expired' ||
  'Authentication session has ended' => context.l10n.serverSignedOutSubtitle,
  _ => localText(
    context,
    'Could not complete the action. Try again.',
    'Tindakan gagal. Silakan coba lagi.',
  ),
};

void localFailure(BuildContext context, Object error) {
  if (!context.mounted) return;
  showAppNotice(localErrorMessage(context, error));
}
