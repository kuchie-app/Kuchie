// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../routes/router_config.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../browse_center/domain/source/source_model.dart';
import '../../../browse_center/presentation/source/widgets/source_context_menu.dart';
import '../../../browse_center/presentation/source_manga_list/controller/source_manga_controller.dart';
import '../../domain/manga/manga_model.dart';

/// The site of extension [sourceId]; null when it has none or can't be asked.
Future<String?> sourceHomeUrl(WidgetRef ref, String? sourceId) async {
  if (sourceId.isBlank) return null;
  try {
    final source = await ref
        .read(sourceProvider(sourceId!).future)
        .timeout(const Duration(seconds: 5));
    return source?.homeUrl.isNotBlank == true ? source!.homeUrl : null;
  } catch (_) {
    return null;
  }
}

/// Opens the site of the extension [manga] comes from; a source without one
/// opens its list here instead.
Future<void> openSeriesSource(
  BuildContext context,
  WidgetRef ref,
  MangaDto manga,
) async {
  final sourceId = manga.source!.id;
  // A series whose extension isn't installed still knows its page.
  final page = Uri.tryParse(manga.realUrl ?? '');
  final homeUrl =
      await sourceHomeUrl(ref, sourceId) ??
      (page != null && page.host.isNotEmpty ? page.origin : null);
  if (!context.mounted) return;
  if (homeUrl != null) return openSourceHomepage(context, ref, homeUrl);
  SourceTypeRoute(
    sourceId: sourceId,
    sourceType: SourceType.POPULAR,
  ).go(context);
}
