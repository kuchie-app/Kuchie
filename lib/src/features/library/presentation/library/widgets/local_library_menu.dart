import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../routes/router_config.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../widgets/ios/apple_glass_toolbar.dart';
import '../../../../local_collection/data/local_library_bridge.dart';
import '../../../../local_collection/presentation/local_ui.dart';
import 'library_random_entry.dart';

/// The Library's More menu in Local mode, in place of the server's update
/// menu: what this iPhone's library can do.
class LocalLibraryMenu extends ConsumerWidget {
  const LocalLibraryMenu({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actions = ref.watch(localLibraryActionsProvider);
    return AppleGlassToolbarButton(
      id: 'local-library-overflow',
      symbol: 'ellipsis',
      label: context.l10n.more,
      fallbackIcon: FluentIcons.more_vertical_24_regular,
      onPressed: null,
      menu: [
        if (actions.checkUpdates case final check?)
          AppleGlassToolbarMenuItem(
            id: 'local-check-updates',
            title: context.l10n.globalUpdate,
            symbol: 'arrow.clockwise',
            fallbackIcon: FluentIcons.arrow_sync_24_regular,
            onSelected: check,
          ),
        AppleGlassToolbarMenuItem(
          id: 'random-entry',
          title: context.l10n.openRandomEntry,
          symbol: 'shuffle',
          fallbackIcon: FluentIcons.arrow_shuffle_24_regular,
          onSelected: randomLibraryEntryAction(context, ref),
        ),
        AppleGlassToolbarMenuItem(
          id: 'duplicates',
          title: context.l10n.duplicatedEntries,
          symbol: 'square.on.square',
          fallbackIcon: FluentIcons.copy_24_regular,
          onSelected: () => const LibraryDuplicatesRoute().push(context),
        ),
        if (actions.importManga case final import?)
          AppleGlassToolbarMenuItem(
            id: 'local-file-import',
            title: localText(context, 'Import manga', 'Impor manga'),
            symbol: 'folder.badge.plus',
            fallbackIcon: Icons.create_new_folder_outlined,
            onSelected: import,
          ),
        if (actions.newCategory case final create?)
          AppleGlassToolbarMenuItem(
            id: 'local-new-category',
            title: localText(context, 'New category', 'Kategori baru'),
            symbol: 'plus',
            fallbackIcon: Icons.add,
            onSelected: create,
          ),
      ],
    );
  }
}
