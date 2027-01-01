// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../constants/enum.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../widgets/app_bottom_sheet.dart';
import '../../../../widgets/panel/panel_rows.dart';
import '../../../../widgets/panel/panel_sheet.dart';
import '../../../local_collection/presentation/local_ui.dart';
import '../../domain/book_look.dart';
import '../book_look_providers.dart';

/// How the text looks. The page behind the sheet stays in view and follows
/// every change.
Future<void> showBookLook(BuildContext context) => showAppBottomSheet<void>(
  context: context,
  barrierColor: Colors.transparent,
  toBottomEdge: true,
  builder: (_) => const _BookLookSheet(),
);

class _BookLookSheet extends ConsumerWidget {
  const _BookLookSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = watchBookLook(context, ref);
    void size(int change) => ref
        .read(bookFontSizeProvider.notifier)
        .update(
          (look.fontSize + change).clamp(
            BookLook.minFontSize,
            BookLook.maxFontSize,
          ),
        );
    return PanelSheet(
      title: context.l10n.migrateReaderSettings,
      children: [
        PanelCard(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    tooltip: localText(
                      context,
                      'Smaller text',
                      'Perkecil teks',
                    ),
                    onPressed: look.fontSize > BookLook.minFontSize
                        ? () => size(-1)
                        : null,
                    icon: const Icon(FluentIcons.font_decrease_24_regular),
                  ),
                  Text(
                    '${look.fontSize}',
                    style: context.textTheme.titleMedium,
                  ),
                  IconButton(
                    tooltip: localText(context, 'Larger text', 'Perbesar teks'),
                    onPressed: look.fontSize < BookLook.maxFontSize
                        ? () => size(1)
                        : null,
                    icon: const Icon(FluentIcons.font_increase_24_regular),
                  ),
                ],
              ),
            ),
            PanelSegmentRow<BookFont>(
              options: [
                (BookFont.book, localText(context, 'Book', 'Buku')),
                (BookFont.serif, 'Serif'),
                (BookFont.sans, 'Sans'),
              ],
              value: look.font,
              onChanged: ref.read(bookFontProvider.notifier).update,
            ),
            PanelSegmentRow<BookSpacing>(
              options: [
                (BookSpacing.tight, localText(context, 'Tight', 'Rapat')),
                (BookSpacing.normal, localText(context, 'Normal', 'Sedang')),
                (BookSpacing.wide, localText(context, 'Wide', 'Lega')),
              ],
              value: look.spacing,
              onChanged: ref.read(bookSpacingProvider.notifier).update,
            ),
          ],
        ),
        PanelCard(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final paper in BookPaper.values)
                    _PaperButton(
                      paper: paper,
                      selected: paper == look.paper,
                      onSelected: () =>
                          ref.read(bookPaperProvider.notifier).update(paper),
                    ),
                ],
              ),
            ),
            PanelSegmentRow<bool>(
              options: [
                (false, localText(context, 'Pages', 'Halaman')),
                (true, localText(context, 'Scroll', 'Gulir')),
              ],
              value: look.scroll,
              onChanged: ref.read(bookScrollProvider.notifier).update,
            ),
          ],
        ),
      ],
    );
  }
}

class _PaperButton extends StatelessWidget {
  const _PaperButton({
    required this.paper,
    required this.selected,
    required this.onSelected,
  });

  final BookPaper paper;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: switch (paper) {
        BookPaper.white => localText(context, 'White paper', 'Kertas putih'),
        BookPaper.sepia => localText(context, 'Sepia paper', 'Kertas sepia'),
        BookPaper.dark => localText(context, 'Dark paper', 'Kertas gelap'),
        BookPaper.black => localText(context, 'Black paper', 'Kertas hitam'),
      },
      excludeSemantics: true,
      child: Material(
        color: paper.background,
        shape: CircleBorder(
          side: BorderSide(
            color: selected ? colors.primary : colors.outlineVariant,
            width: selected ? 3 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onSelected,
          child: SizedBox.square(
            dimension: 48,
            child: Center(
              child: Text(
                'Aa',
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  color: paper.text,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
