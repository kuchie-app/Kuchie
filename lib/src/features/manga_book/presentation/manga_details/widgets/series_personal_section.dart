import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../widgets/desktop/desktop_page_frame.dart';
import 'manga_description.dart';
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
                        Expanded(child: NotesPreview(notes: notes.trim())),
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

/// The first lines of the notes with their bold, italics and lists, faded
/// out when there is more. Taps go to the card, so links don't open here.
class NotesPreview extends StatefulWidget {
  const NotesPreview({super.key, required this.notes, this.lines = 3});

  final String notes;
  final int lines;

  @override
  State<NotesPreview> createState() => _NotesPreviewState();
}

class _NotesPreviewState extends State<NotesPreview> {
  final _scroll = ScrollController();
  bool _more = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void didUpdateWidget(NotesPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.notes != widget.notes) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    }
  }

  void _measure() {
    if (!mounted || !_scroll.hasClients) return;
    final more = _scroll.position.maxScrollExtent > 0;
    if (more != _more) setState(() => _more = more);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = context.textTheme.bodyMedium ?? const TextStyle();
    final lineHeight = (style.fontSize ?? 14) * (style.height ?? 1.43);
    final sheet = markdownStyleSheetFromTheme(
      context.theme,
    ).copyWith(p: style, listBullet: style, blockSpacing: 4);
    Widget preview = ConstrainedBox(
      constraints: BoxConstraints(maxHeight: lineHeight * widget.lines),
      child: SingleChildScrollView(
        controller: _scroll,
        physics: const NeverScrollableScrollPhysics(),
        child: IgnorePointer(
          child: MarkdownBody(data: widget.notes, styleSheet: sheet),
        ),
      ),
    );
    if (_more) {
      // dstIn keeps only the gradient's opacity, so any opaque colour works.
      final solid = Theme.of(context).colorScheme.onSurface;
      preview = ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) => LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [solid, solid, solid.withValues(alpha: 0)],
          stops: const [0, 0.6, 1],
        ).createShader(bounds),
        child: preview,
      );
    }
    return preview;
  }
}
