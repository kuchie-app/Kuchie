// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/urls.dart';
import '../features/local_collection/presentation/local_ui.dart';
import '../global_providers/package_info.dart';
import '../utils/launch_url_in_web.dart';
import '../utils/misc/toast/toast.dart';

/// Why a web page failed, as far as the system tells.
String? webPageFailureReason(
  BuildContext context,
  String host,
  String? failure,
) => switch (failure) {
  'offline' => localText(
    context,
    'No internet connection.',
    'Tidak ada koneksi internet.',
  ),
  'notFound' => localText(
    context,
    "$host wasn't found. It may be gone, or blocked by your internet provider.",
    '$host tidak ditemukan. Mungkin sudah tutup, atau diblokir provider internet Anda.',
  ),
  'noAnswer' => localText(
    context,
    "$host isn't answering. Try again later.",
    '$host tidak menjawab. Coba lagi nanti.',
  ),
  'notSecure' => localText(
    context,
    '$host has no secure connection, or your internet provider blocks it.',
    'Koneksi ke $host tidak aman, atau diblokir provider internet Anda.',
  ),
  _ => null,
};

/// A new issue for Kuchie about [current], for the reader to finish and send.
Future<void> reportWebsiteIssue(
  BuildContext context,
  WidgetRef ref,
  Uri current,
  Toast? toast,
) async {
  final page = current.replace(queryParameters: const {}, fragment: '');
  final address = '$page'.replaceFirst(RegExp(r'[?#]+$'), '');
  final version = ref.read(packageInfoProvider).version;
  final issue = Uri.parse('${KuchieLinks.project}/issues/new').replace(
    queryParameters: {
      'title': 'Website issue: ${page.host}',
      'body': 'Page: $address\nKuchie $version\n\nWhat goes wrong:\n',
    },
  );
  await launchUrlExternally(context, '$issue', toast);
}
