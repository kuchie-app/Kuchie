// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/foundation.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../constants/db_keys.dart';
import '../../../../../constants/enum.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../local_collection/presentation/local_ui.dart';
import '../../../../settings/presentation/reader/widgets/reader_general_prefs/reader_general_prefs.dart';
import 'page_sharpness.dart';

/// Where [page] stands at the level chosen, or null with sharpening off or
/// before the page is on screen.
PageSharpness? _usePageSharpness(WidgetRef ref, String? page) {
  final chosen =
      ref.watch(pageSharpenKeyProvider) ?? DBKeys.pageSharpen.initial;
  useListenable(pageSharpness);
  if (kIsWeb || chosen == PageSharpen.off) return null;
  final now = pageSharpness[page];
  if (now == null || now.stage == SharpenStage.loading) return null;
  // Reported before the level was changed: its new version is on its way.
  return chosen != PageSharpen.auto && now.level != chosen
      ? (stage: SharpenStage.working, level: chosen)
      : now;
}

/// With the Sharpen pages choices in the reader: how the page on screen came
/// out. Nothing with sharpening off.
class PageSharpnessLine extends HookConsumerWidget {
  const PageSharpnessLine({super.key, required this.page});

  final String? page;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = _usePageSharpness(ref, page);
    if (now == null) return const SizedBox.shrink();
    final status = switch (now.stage) {
      SharpenStage.loading ||
      SharpenStage.working => localText(context, 'Sharpening…', 'Mempertajam…'),
      SharpenStage.sharpened => now.level.toLocale(context),
      SharpenStage.asIs => localText(context, 'Already sharp', 'Sudah tajam'),
      SharpenStage.notPossible => localText(
        context,
        'Too large to sharpen',
        'Terlalu besar untuk dipertajam',
      ),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text(
        localText(context, 'This page: $status', 'Halaman ini: $status'),
        style: context.textTheme.bodyMedium?.copyWith(
          color: context.theme.colorScheme.primary,
        ),
      ),
    );
  }
}
