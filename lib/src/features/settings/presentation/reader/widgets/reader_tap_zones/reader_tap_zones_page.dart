import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../search/settings_highlight_target.dart';
import '../../../../widgets/settings_group_card/settings_group_card.dart';
import '../reader_paged_prefs/reader_paged_prefs.dart';
import '../reader_setting_tiles.dart';
import '../tap_zones_overlay/tap_zones_overlay.dart';
import 'reader_tap_zones_editor.dart';
import 'reader_tap_zones_ios.dart';

class ReaderTapZonesPage extends HookConsumerWidget {
  const ReaderTapZonesPage({super.key, this.longStripFirst = false});

  final bool longStripFirst;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final longStrip = useState(longStripFirst);
    return Column(
      children: [
        ReaderSettingSegments<bool>(
          values: const [false, true],
          selected: longStrip.value,
          labelOf: (strip) => strip
              ? context.l10n.readerGroupWebtoonViewer
              : context.l10n.readerGroupPagerViewer,
          onSelected: (strip) => longStrip.value = strip,
        ),
        // iOS: a phone with the zones beside a legend, then a list.
        if (settingsUseIOSGroups(context))
          SettingsHighlightTarget(
            key: ValueKey(longStrip.value),
            id: longStrip.value ? 'longStripTapZones' : 'pagedTapZones',
            child: ReaderTapZonesIOS(longStrip: longStrip.value),
          )
        else
          SettingsGroupCard(
            children: [
              SettingsHighlightTarget(
                key: ValueKey(longStrip.value),
                id: longStrip.value ? 'longStripTapZones' : 'pagedTapZones',
                child: ReaderTapZonesEditor(longStrip: longStrip.value),
              ),
            ],
          ),
        const SizedBox(height: 16),
        SettingsGroupCard(
          children: [
            SettingsHighlightTarget(
              id: 'smallerTapZones',
              child: ReaderBoolTile(
                title: context.l10n.smallerTapZones,
                value: ref.watch(smallerTapZonesProvider).ifNull(),
                onChanged: ref.read(smallerTapZonesProvider.notifier).update,
              ),
            ),
            const SettingsHighlightTarget(
              id: 'showTapZonesOverlay',
              child: ShowTapZonesOverlayTile(),
            ),
          ],
        ),
      ],
    );
  }
}
