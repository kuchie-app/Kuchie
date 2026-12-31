// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../constants/db_keys.dart';
import '../../../../../constants/enum.dart';
import '../../../../local_collection/presentation/local_ui.dart';
import '../../../../settings/presentation/reader/widgets/reader_general_prefs/reader_general_prefs.dart';
import '../widgets/chrome/reader_chrome.dart';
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

/// With the reader's bars open: whether the page on screen is sharpened, and
/// at which level.
class PageSharpnessLabel extends HookConsumerWidget {
  const PageSharpnessLabel({super.key, required this.page, required this.dark});

  final String? page;
  final bool dark;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = _usePageSharpness(ref, page);
    final stage = now?.stage;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: now == null
          ? const SizedBox.shrink()
          : ReaderOverlayBadge(
              dark: dark,
              leading: (color) => Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: stage == SharpenStage.working
                    ? SizedBox.square(
                        dimension: 11,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.6,
                          color: color,
                        ),
                      )
                    : Icon(
                        stage == SharpenStage.sharpened
                            ? FluentIcons.image_sparkle_16_filled
                            : FluentIcons.info_16_regular,
                        size: 14,
                        color: color,
                      ),
              ),
              text: switch (now.stage) {
                SharpenStage.loading || SharpenStage.working => localText(
                  context,
                  'Sharpening…',
                  'Mempertajam…',
                ),
                SharpenStage.sharpened =>
                  '${localText(context, 'Sharpened', 'Dipertajam')} · '
                      '${now.level.toLocale(context)}',
                SharpenStage.asIs => localText(
                  context,
                  'Already sharp',
                  'Sudah tajam',
                ),
                SharpenStage.notPossible => localText(
                  context,
                  'Too large to sharpen',
                  'Terlalu besar untuk dipertajam',
                ),
              },
            ),
    );
  }
}
