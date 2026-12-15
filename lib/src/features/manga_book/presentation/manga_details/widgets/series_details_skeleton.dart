import 'package:material_ui/material_ui.dart';

import '../../../../../constants/app_sizes.dart';
import '../../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../../local_collection/presentation/local_ui.dart';
import 'chapter_list_skeleton.dart';

/// Lines where the description will land, as tall as the folded text with
/// its arrow, so the page below stays put when it arrives.
class SeriesDescriptionSkeleton extends StatelessWidget {
  const SeriesDescriptionSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style;
    final line = MediaQuery.textScalerOf(
      context,
    ).scale((style.fontSize ?? 14) * (style.height ?? 1.4));
    return Semantics(
      label: localText(context, 'Loading details…', 'Memuat detail…'),
      child: Padding(
        padding: KEdgeInsets.a16.size.onDesktopPageLine(context),
        child: SkeletonPulse(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final width in const [1.0, .94, .98, .9, .56])
                SizedBox(
                  height: line,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FractionallySizedBox(
                      widthFactor: width,
                      child: const SkeletonBar(height: 12),
                    ),
                  ),
                ),
              // The arrow that unfolds the text.
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }
}

/// Chip shapes where the tags will land.
class SeriesTagsSkeleton extends StatelessWidget {
  const SeriesTagsSkeleton({super.key});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(
        16,
        0,
        16,
        12,
      ).onDesktopPageLine(context),
      child: const SkeletonPulse(
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            SkeletonBar(width: 84, height: 32, radius: 16),
            SkeletonBar(width: 68, height: 32, radius: 16),
            SkeletonBar(width: 92, height: 32, radius: 16),
            SkeletonBar(width: 60, height: 32, radius: 16),
          ],
        ),
      ),
    ),
  );
}
