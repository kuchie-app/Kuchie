import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/shown_names.dart';
import '../../../../routes/router_config.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../widgets/desktop/desktop_top_bar.dart';
import '../../../../widgets/emoticons.dart';
import '../../../../widgets/ios/scroll_under_scaffold.dart';
import '../../../../widgets/server_image.dart';
import '../../../../widgets/settling_loading_view.dart';
import '../../../../widgets/shell/detail_navigation_shell_screen.dart';
import '../../../local_collection/presentation/local_ui.dart';
import '../../../settings/widgets/settings_group_card/settings_group_card.dart';
import '../../../sync/controller/sync_settling.dart';
import '../../domain/content_rating.dart';
import '../../domain/source/source_model.dart';
import '../source/controller/source_controller.dart';
import 'controller/extension_controller.dart';
import 'widgets/extension_info_content.dart';
import 'widgets/extension_list_tile.dart';

class ExtensionInfoScreen extends HookConsumerWidget {
  const ExtensionInfoScreen({super.key, required this.pkgName});
  final String pkgName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final extensions = ref.watch(extensionProvider);
    final sources = ref.watch(sourceListProvider);
    final running = useState<String?>(null);
    final topBar = showsMergedTopBar(context);
    final title = Text(context.l10n.extensionInfo);
    final body = extensions.showUiWhenData(context, (data) {
      final extension = data?.where((e) => e.pkgName == pkgName).firstOrNull;
      if (extension == null) {
        // Not listed yet while a sync brings it, gone otherwise.
        return ref.watch(syncSettlingProvider)
            ? const SettlingLoadingView()
            : Emoticons(
                title: localText(
                  context,
                  'Extension is missing or disabled.',
                  'Ekstensi tidak ada atau dinonaktifkan.',
                ),
              );
      }
      final store = extension.extensionStore?.name ?? extension.storeIndexUrl;
      return ExtensionInfoContent(
        name: extension.name,
        language: browseGroupName(context.l10n, extension.lang.toLowerCase()),
        version: extension.versionName,
        restricted: isNsfwFromWarning(extension.contentWarning),
        store: store.isNotBlank ? store : null,
        library: extension.extensionLib.isNotBlank
            ? extension.extensionLib
            : null,
        icon: ServerImageWithCpi(
          isLoading: false,
          url: extension.iconUrl,
          outerSize: const Size.square(ExtensionInfoContent.iconSize),
          innerSize: const Size.square(28),
        ),
        actions: ExtensionInfoActions(
          extension: extension,
          runningAction: running,
          ref: ref,
        ),
        sources: sources.showUiWhenData(context, (items) {
          final own = [
            for (final source in items ?? const <SourceDto>[])
              if (source.$extension.pkgName == pkgName) source,
          ];
          if (own.isEmpty) return const SizedBox.shrink();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SettingsGroupHeading(label: context.l10n.sources),
              SettingsGroupCard(
                children: [
                  for (final source in own)
                    SettingsImageRow(
                      image: ServerImageWithCpi(
                        isLoading: false,
                        url: source.iconUrl,
                        outerSize: const Size.square(
                          SettingsImageRow.imageSize,
                        ),
                        innerSize: const Size.square(18),
                      ),
                      title: source.displayName,
                      // Sources of one extension differ by language.
                      subtitle: [
                        browseGroupName(
                          context.l10n,
                          source.lang.toLowerCase(),
                        ),
                        if (isNsfwFromWarning(source.contentWarning))
                          context.l10n.nsfw18,
                      ].join(' · '),
                      onTap: () => SourceTypeRoute(
                        sourceId: source.id,
                        sourceType: SourceType.POPULAR,
                      ).push(context),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (source.supportsLatest)
                            TextButton(
                              onPressed: () => SourceTypeRoute(
                                sourceId: source.id,
                                sourceType: SourceType.LATEST,
                              ).push(context),
                              child: Text(context.l10n.latest),
                            ),
                          if (source.isConfigurable)
                            IconButton(
                              tooltip: context.l10n.settings,
                              icon: const Icon(FluentIcons.settings_24_regular),
                              onPressed: () => SourcePreferenceRoute(
                                sourceId: source.id,
                              ).push(context),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          );
        }, refresh: () => ref.invalidate(sourceListProvider)),
      );
    }, refresh: () => ref.invalidate(extensionProvider));
    final scaffold = ScrollUnderScaffold(
      appBar: topBar ? null : detailNavigationAppBar(context, title: title),
      body: body,
    );
    return titleTopBarSlot(
      topBar: topBar,
      leading: detailNavigationBackButton(context),
      title: title,
      child: scaffold,
    );
  }
}
