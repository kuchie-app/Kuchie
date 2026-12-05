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

/// Opens the extension [manga] comes from, at its popular list, as Browse
/// does; Extensions when it isn't installed here, so it can be.
Future<void> openSeriesSource(
  BuildContext context,
  WidgetRef ref,
  MangaDto manga,
) async {
  final sourceId = manga.source!.id;
  SourceDto? source;
  try {
    source = await ref
        .read(sourceProvider(sourceId).future)
        .timeout(const Duration(seconds: 5));
  } catch (_) {}
  if (!context.mounted) return;
  // Pushed, so back returns to the series.
  if (source == null) {
    await const BrowseExtensionRoute().push<void>(context);
    return;
  }
  await SourceTypeRoute(
    sourceId: sourceId,
    sourceType: SourceType.POPULAR,
  ).push<void>(context);
}
