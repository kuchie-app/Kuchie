import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../../search/settings_highlight_target.dart';
import '../../../../widgets/settings_group_card/settings_group_card.dart';
import '../reader_setting_tiles.dart';
import 'reader_padding_slider.dart';

class ReaderSidePaddingPage extends HookWidget {
  const ReaderSidePaddingPage({super.key});

  @override
  Widget build(BuildContext context) {
    final landscape = useState(false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ReaderSettingSegments<bool>(
          values: const [false, true],
          selected: landscape.value,
          labelOf: (value) =>
              value ? context.l10n.landscape : context.l10n.portrait,
          onSelected: (value) => landscape.value = value,
        ),
        SettingsGroupCard(
          children: [
            SettingsHighlightTarget(
              id: 'readerPadding',
              child: ReaderSidePaddingSlider(
                title: context.l10n.readerGroupWebtoonViewer,
                longStrip: true,
                landscape: landscape.value,
              ),
            ),
            ReaderSidePaddingSlider(
              title: context.l10n.readerGroupPagerViewer,
              longStrip: false,
              landscape: landscape.value,
            ),
          ],
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(28, 8, 28, 0).onDesktopPageLine(context),
          child: Text(
            context.l10n.sidePaddingSubtitle,
            style: context.textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}
