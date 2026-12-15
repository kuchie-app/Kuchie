// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../routes/router_config.dart';
import '../../../../utils/extensions/custom_extensions.dart';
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

/// Whether a tap is already opening a series' extension: the source can take
/// seconds to answer while its extension lists chapters, and every waiting
/// tap then pushed the same page at once.
var _openingSource = false;

/// Opens the extension [manga] comes from, at its popular list, above the
/// series; Extensions only when it is known not to be installed here.
Future<void> openSeriesSource(
  BuildContext context,
  WidgetRef ref,
  MangaDto manga,
) async {
  if (_openingSource) return;
  _openingSource = true;
  try {
    final sourceId = manga.source!.id;
    final provider = sourceProvider(sourceId);
    // Known already: open at once.
    final known = ref.read(provider).hasValue;
    var missing = known && ref.read(provider).value == null;
    if (!known) {
      try {
        missing =
            await ref
                .read(provider.future)
                .timeout(const Duration(seconds: 5)) ==
            null;
      } catch (_) {
        // No answer yet: the source page waits for it itself.
      }
    }
    if (!context.mounted) return;
    if (missing) {
      // Not installed: Browse's Extensions tab, switched to as the tab bar
      // does. Pushed from the series, Browse's own route switched the tab
      // shell under it and left Browse blank (and stuck) afterwards.
      const BrowseExtensionRoute().go(context);
    } else {
      // Pushed, so back returns to the series.
      await SeriesSourceRoute(sourceId: sourceId).push<void>(context);
    }
  } finally {
    _openingSource = false;
  }
}
