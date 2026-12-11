import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../widgets/desktop/desktop_page_frame.dart';
import 'manga_rating_bar.dart';

/// Your own layer on a series: the rating, and the notes as a card when
/// there are some. Notes start from the More menu, so a series without
/// them shows no empty button; your tags change on the edit page.
class SeriesPersonalSection extends StatelessWidget {
  const SeriesPersonalSection({
    super.key,
    required this.rating,
    required this.onRate,
    required this.notes,
    required this.onEditNotes,
  });

  final int rating;
  final Future<void> Function(int rating) onRate;
  final String notes;
  final VoidCallback onEditNotes;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RatingStars(rating: rating, onChanged: onRate),
        if (notes.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              16,
              4,
              16,
              8,
            ).onDesktopPageLine(context),
            child: Semantics(
              button: true,
              label: context.l10n.editNotes,
              child: Material(
                color: colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onEditNotes,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          FluentIcons.note_24_regular,
                          size: 18,
                          color: colors.onSurfaceVariant,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            notes.trim(),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: context.textTheme.bodyMedium,
                          ),
                        ),
                        Icon(
                          FluentIcons.chevron_right_20_regular,
                          size: 18,
                          color: colors.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
