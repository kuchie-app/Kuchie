import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/misc/toast/toast.dart';
import '../../../../widgets/desktop/desktop_top_bar.dart';
import '../../../../widgets/ios/side_bar.dart';
import '../../../../widgets/popup_widgets/confirm_action.dart';
import '../../../sync/controller/series_sides.dart';
import '../../data/manga_book/manga_book_repository.dart';
import 'controller/manga_details_controller.dart';
import 'widgets/manga_notes_save.dart';
import 'widgets/manga_notes_toolbar.dart';

class MangaNotesScreen extends HookConsumerWidget {
  const MangaNotesScreen({
    super.key,
    required this.mangaId,
    required this.seriesTitle,
    required this.initialNotes,
    required this.existingMetas,
  });

  final int mangaId;
  final String seriesTitle;
  final String initialNotes;
  final Map<String, String> existingMetas;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = useTextEditingController(text: initialNotes);
    final saved = useRef(false);
    final leaving = useRef(false);

    Future<bool> save() async {
      if (saved.value || controller.text == initialNotes) return true;
      if (controller.text.trimRight().isEmpty &&
          initialNotes.trimRight().isNotEmpty) {
        if (!await confirmAction(
              context,
              title: context.l10n.confirmDeleteNoteTitle,
              message: context.l10n.confirmDeleteNoteMessage,
              action: context.l10n.delete,
            ) ||
            !context.mounted) {
          return false;
        }
      }
      final id = await ref.read(seriesSidesProvider).current(mangaId);
      if (!context.mounted) return false;
      final ok = await persistMangaNotes(
        repository: ref.read(mangaBookRepositoryProvider),
        mangaId: id,
        rawText: controller.text,
        onSaved: () {
          if (context.mounted) {
            ref.invalidate(mangaWithIdProvider(mangaId: id));
          }
        },
      );
      saved.value = ok;
      if (!ok && context.mounted) {
        ref
            .read(toastProvider)
            ?.showError(context.l10n.errorSomethingWentWrong);
      }
      return ok;
    }

    Future<void> leave() async {
      if (leaving.value) return;
      leaving.value = true;
      final ok = await save();
      leaving.value = false;
      if (ok && context.mounted) Navigator.of(context).pop();
    }

    final topBar = showsMergedTopBar(context);
    final back = IconButton(
      icon: const Icon(FluentIcons.arrow_left_24_regular),
      onPressed: leave,
    );
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(context.l10n.editNotes),
        Text(
          seriesTitle,
          style: context.textTheme.bodySmall,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(leave());
      },
      child: titleTopBarSlot(
        topBar: topBar,
        leading: back,
        title: title,
        child: Scaffold(
          appBar: topBar
              ? null
              : SideAppBar(AppBar(leading: back, title: title)),
          body: Column(
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  // New notes start typing; saved ones open to read first.
                  autofocus: initialNotes.trim().isEmpty,
                  maxLines: null,
                  expands: true,
                  textAlignVertical: TextAlignVertical.top,
                  decoration: InputDecoration(
                    hintText: context.l10n.notes,
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.all(16),
                  ),
                ),
              ),
              SafeArea(
                top: false,
                child: Row(
                  children: [
                    Expanded(
                      child: MangaNotesFormatToolbar(controller: controller),
                    ),
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: controller,
                      builder: (context, value, _) => Padding(
                        padding: const EdgeInsets.only(right: 16),
                        child: Text('${value.text.length}'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
