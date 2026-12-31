// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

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

class _Working extends StatelessWidget {
  const _Working({required this.color});

  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 11,
    child: CircularProgressIndicator(strokeWidth: 1.6, color: color),
  );
}

/// In front of the page number: a turning ring while the page on screen is
/// being sharpened, the Sharpen button's sign once it is, and nothing for a
/// page shown as it is.
class PageSharpnessIcon extends HookConsumerWidget {
  const PageSharpnessIcon({super.key, required this.page, this.color});

  final String? page;
  final Color? color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = _usePageSharpness(ref, page);
    final working = now?.stage == SharpenStage.working;
    // Pages are mostly ready ahead of time: only a wait that can be felt
    // shows the ring.
    final slow = useState(false);
    useEffect(() {
      slow.value = false;
      if (!working) return null;
      final wait = Timer(
        const Duration(milliseconds: 250),
        () => slow.value = true,
      );
      return wait.cancel;
    }, [working, page]);
    final Widget sign;
    if (working && slow.value) {
      sign = Semantics(
        label: localText(context, 'Sharpening…', 'Mempertajam…'),
        child: _Working(color: color),
      );
    } else if (now?.stage == SharpenStage.sharpened) {
      sign = Icon(
        FluentIcons.image_sparkle_16_filled,
        size: 13,
        color: color,
        semanticLabel: localText(context, 'Sharpened', 'Dipertajam'),
      );
    } else {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 5),
      child: sign,
    );
  }
}

/// After another level is picked in the reader: that the page is being
/// sharpened, then how it came out, for a moment.
class PageSharpnessLabel extends HookConsumerWidget {
  const PageSharpnessLabel({super.key, required this.page, required this.dark});

  final String? page;
  final bool dark;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = _usePageSharpness(ref, page);
    final shown = useState(false);
    ref.listen(pageSharpenKeyProvider, (before, next) {
      shown.value = before != next && next != PageSharpen.off;
    });
    final stage = now?.stage;
    useEffect(() {
      if (!shown.value) return null;
      final hide = Timer(
        // A page that does not load is not waited for.
        stage == null || stage == SharpenStage.working
            ? const Duration(seconds: 10)
            : const Duration(milliseconds: 1800),
        () => shown.value = false,
      );
      return hide.cancel;
    }, [shown.value, stage, now?.level]);

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: !shown.value || now == null
          ? const SizedBox.shrink()
          : ReaderOverlayBadge(
              dark: dark,
              leading: (color) => Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: stage == SharpenStage.working
                    ? _Working(color: color)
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
