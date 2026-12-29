// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/db_keys.dart';
import '../../../../../../constants/enum.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/motion/reduce_motion.dart';
import '../../../../../../utils/theme/brand.dart';
import '../../../../../../widgets/compact_switch.dart';
import '../../../../../../widgets/ios/apple_glass_capability.dart';
import '../../../../../../widgets/ios/apple_glass_surface.dart';
import '../../../../../settings/presentation/reader/widgets/reader_webtoon_prefs/reader_webtoon_prefs.dart';
import '../../controller/auto_scroll_controller.dart';
import 'reader_side_seekbar.dart';

class ReaderUtilsBar extends ConsumerWidget {
  const ReaderUtilsBar({
    super.key,
    required this.expanded,
    required this.readerMode,
    this.floating = false,
  });

  /// Owned by [ReaderWrapper]; flipped by this bar's own chevron handle.
  final ValueNotifier<bool> expanded;

  /// Resolved reading mode, used to pick scroll-vs-advance wording, interval,
  /// and whether the smooth/jump option is meaningful.
  final ReaderMode readerMode;
  final bool floating;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = context.theme.colorScheme;
    final corner = ReaderCornerInset.of(context);
    final active = ref.watch(autoScrollActiveProvider);

    // Scroll and page advance share a toggle but retain separate intervals.
    final isScrollMode =
        readerMode == ReaderMode.webtoon ||
        readerMode == ReaderMode.continuousVertical;

    final int interval;
    if (isScrollMode) {
      interval =
          ref.watch(autoScrollIntervalSecondsProvider) ??
          DBKeys.autoScrollIntervalSeconds.initial;
    } else {
      interval =
          ref.watch(autoAdvanceIntervalSecondsProvider) ??
          DBKeys.autoAdvanceIntervalSeconds.initial;
    }

    void setInterval(int value) {
      final clamped = value.clamp(1, 30);
      if (isScrollMode) {
        ref.read(autoScrollIntervalSecondsProvider.notifier).update(clamped);
      } else {
        ref.read(autoAdvanceIntervalSecondsProvider.notifier).update(clamped);
      }
    }

    final label = isScrollMode
        ? context.l10n.autoScroll
        : context.l10n.autoAdvance;

    final controls = Row(
      children: [
        CompactSwitch(
          value: active,
          activeThumbColor: cs.primary,
          onChanged: (_) =>
              ref.read(autoScrollActiveProvider.notifier).toggle(),
        ),
        Expanded(
          child: Text(
            label,
            style: TextStyle(color: cs.onSurface),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        // Faster = shorter interval, so "-" lowers seconds.
        IconButton(
          icon: Icon(FluentIcons.subtract_24_regular, color: cs.onSurface),
          onPressed: () => setInterval(interval - 1),
        ),
        Text(
          context.l10n.autoScrollSeconds(interval),
          style: TextStyle(color: cs.onSurface),
        ),
        IconButton(
          icon: Icon(FluentIcons.add_24_regular, color: cs.onSurface),
          onPressed: () => setInterval(interval + 1),
        ),
      ],
    );
    final duration = context.reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 200);

    // Floating chrome is Liquid Glass; the open panel is a glass card.
    if (floating && appleGlassEnabled(context)) {
      return ValueListenableBuilder<bool>(
        valueListenable: expanded,
        builder: (context, isOpen, _) => AnimatedSize(
          duration: duration,
          curve: Curves.fastOutSlowIn,
          alignment: Alignment.topCenter,
          child: !isOpen
              ? const SizedBox(width: double.infinity, height: 0)
              : Padding(
                  padding: corner + const EdgeInsets.fromLTRB(12, 6, 12, 0),
                  // A landscape phone would stretch it edge to edge.
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: AppleGlassSurface(
                      child: Material(
                        type: MaterialType.transparency,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 4,
                          ),
                          child: controls,
                        ),
                      ),
                    ),
                  ),
                ),
        ),
      );
    }

    return Material(
      color: readerNavSurface(cs),
      child: ValueListenableBuilder<bool>(
        valueListenable: expanded,
        builder: (context, isOpen, _) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedSize(
              duration: duration,
              curve: Curves.fastOutSlowIn,
              alignment: Alignment.topCenter,
              child: !isOpen
                  ? const SizedBox(width: double.infinity, height: 0)
                  : Padding(
                      padding:
                          corner +
                          const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 4,
                          ),
                      child: controls,
                    ),
            ),
            if (!floating)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: SizedBox(
                  height: 30,
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    iconSize: 26,
                    visualDensity: VisualDensity.compact,
                    tooltip: label,
                    onPressed: () => expanded.value = !expanded.value,
                    icon: Icon(
                      isOpen
                          ? FluentIcons.chevron_up_24_regular
                          : FluentIcons.chevron_down_24_regular,
                      color: cs.onSurface,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
