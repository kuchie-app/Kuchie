// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../constants/enum.dart';
import '../../../../graphql/__generated__/schema.graphql.dart';
import '../../../../routes/navigation.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/misc/toast/toast.dart';
import '../../../../widgets/app_bottom_sheet.dart';
import '../../../../widgets/desktop/desktop_top_bar.dart';
import '../../../../widgets/faq_card.dart';
import '../../../../widgets/ios/apple_glass_capability.dart';
import '../../../../widgets/ios/apple_glass_toolbar.dart';
import '../../../../widgets/popup_widgets/confirm_action.dart';
import '../../../../widgets/server_image.dart';
import '../../../../widgets/shell/detail_navigation_shell_screen.dart';
import '../../../library/presentation/library/controller/library_manga_list.dart';
import '../../../settings/widgets/settings_group_card/settings_group_card.dart';
import '../../../sync/controller/series_sides.dart';
import '../../domain/manga/device_covers.dart';
import '../../domain/manga/manga_edits.dart';
import '../../domain/manga/manga_model.dart';
import 'controller/manga_details_controller.dart';
import 'controller/manga_edit_save.dart';
import 'widgets/edit_cover_picker.dart';
import 'widgets/manga_description.dart';

/// Opens the edit page of a library series.
Future<void> openMangaEdit(BuildContext context, int mangaId) =>
    Navigator.of(context).push(
      TypingPageRoute<void>(builder: (_) => MangaEditScreen(mangaId: mangaId)),
    );

/// Everything about a library series the reader can change: cover, title,
/// alternative titles, author, artist, status, description and one tag
/// list. Edits are kept beside the source's data, so a refresh keeps them,
/// and each field can go back to the source on its own.
class MangaEditScreen extends HookConsumerWidget {
  const MangaEditScreen({super.key, required this.mangaId});

  final int mangaId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = ref.watch(mangaWithIdProvider(mangaId: mangaId)).value;
    // The page edits the copy it opened with; a refetch behind it (the
    // save's own, for one) must not reset what the reader typed.
    final opened = useState<MangaDto?>(null);
    if (opened.value == null && loaded != null) {
      opened.value = loaded.sourceRow;
    }
    final source = opened.value;
    if (source == null) {
      final topBar = showsMergedTopBar(context);
      final title = Text(context.l10n.editInfo);
      return titleTopBarSlot(
        topBar: topBar,
        leading: detailNavigationBackButton(context),
        title: title,
        child: Scaffold(
          appBar: topBar ? null : detailNavigationAppBar(context, title: title),
          body: const Center(child: CircularProgressIndicator.adaptive()),
        ),
      );
    }
    return _MangaEditForm(source: source);
  }
}

class _MangaEditForm extends HookConsumerWidget {
  const _MangaEditForm({required this.source});

  /// The row as the source gave it, with the reader's meta.
  final MangaDto source;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final meta = source.metaMap;
    final edits = MangaEdits.fromMeta(meta);
    final userTags = decodeTagList(meta[userTagsMetaKey]) ?? const <String>[];
    final sourceGenres = mergedTags(genres: source.genre, userTags: const []);
    final startTags = mergedTags(
      genres: source.genre,
      userTags: userTags,
      hidden: edits.hiddenGenres,
    );

    final title = useTextEditingController(text: edits.title ?? source.title);
    final author = useTextEditingController(
      text: edits.author ?? source.author ?? '',
    );
    final artist = useTextEditingController(
      text: edits.artist ?? source.artist ?? '',
    );
    final description = useTextEditingController(
      text: edits.description ?? source.description ?? '',
    );
    final altTitles = useState<List<String>>(edits.altTitles ?? const []);
    final status = useState<Enum$MangaStatus>(edits.status ?? source.status);
    final tags = useState<List<String>>(startTags);
    final cover = useState<CoverDraft>(const CoverUnchanged());
    // Rebuild on typing, for the reset buttons and the Save state.
    for (final controller in [title, author, artist, description]) {
      useListenable(controller);
    }

    // What each field saves as: null keeps the source's value.
    String? override(String typed, String? sourceValue) =>
        typed == (sourceValue ?? '') ? null : typed;
    Map<String, String?> wantedMeta() {
      final split = splitTags(genres: sourceGenres, tags: tags.value);
      final typedTitle = title.text.trim();
      return {
        ...MangaEdits(
          title: typedTitle == source.title ? null : typedTitle,
          altTitles: altTitles.value.isEmpty ? null : altTitles.value,
          author: override(author.text.trim(), source.author?.trim()),
          artist: override(artist.text.trim(), source.artist?.trim()),
          description: override(
            description.text.trimRight(),
            source.description?.trimRight(),
          ),
          status: status.value == source.status ? null : status.value,
          hiddenGenres: split.hiddenGenres,
        ).toMeta(),
        userTagsMetaKey: split.userTags.isEmpty
            ? null
            : jsonEncode(split.userTags),
      };
    }

    final changes = changedMeta(meta, wantedMeta());
    final titleMissing = title.text.trim().isEmpty;
    final dirty = changes.isNotEmpty || cover.value is! CoverUnchanged;
    final canSave = dirty && !titleMissing;
    final container = ProviderScope.containerOf(context, listen: false);
    final saving = useRef(false);

    Future<void> save() async {
      if (!canSave || saving.value) return;
      saving.value = true;
      final toast = ref.read(toastProvider);
      final failed = l10n.mangaEditSaveFailed;
      // The page closes at once; the writes run behind it.
      Navigator.of(context).pop();
      final ok = await saveMangaEdits(
        container,
        mangaId: await container.read(seriesSidesProvider).current(source.id),
        currentMeta: meta,
        meta: changes,
        cover: cover.value,
      );
      if (!ok) toast?.showError(failed);
    }

    Future<bool> confirmDiscard() async {
      if (!dirty) return true;
      return confirmAction(
        context,
        title: l10n.mangaEditDiscardTitle,
        message: l10n.mangaEditDiscardMessage,
        action: l10n.mangaEditDiscard,
        destructive: true,
      );
    }

    Future<void> close() async {
      if (await confirmDiscard() && context.mounted) {
        Navigator.of(context).pop();
      }
    }

    final hasCustomCover =
        meta[photoCoverMetaKey] != null ||
        (meta[MangaMetaKeys.customCover.key]?.trim().isNotEmpty ?? false);

    Future<void> restoreAll() async {
      final removedTags = userTags.length;
      final ok = await confirmAction(
        context,
        title: l10n.mangaEditRestoreTitle,
        message: l10n.mangaEditRestoreMessage(removedTags),
        action: l10n.mangaEditRestore,
        destructive: true,
      );
      if (!ok || !context.mounted) return;
      final toast = ref.read(toastProvider);
      final restoredMsg = l10n.mangaEditRestored;
      final undoLabel = l10n.undo;
      final failed = l10n.mangaEditSaveFailed;
      final reset = changedMeta(meta, sourceDataMeta());
      final previous = {for (final key in reset.keys) key: meta[key]};
      final photo = meta[photoCoverMetaKey];
      final link = meta[MangaMetaKeys.customCover.key];
      // A Local cover is a file the reset deletes: keep a copy for Undo.
      File? keptCover;
      if (link != null && link.startsWith('file:')) {
        try {
          final directory = await Directory.systemTemp.createTemp(
            'kuchie-undo-',
          );
          keptCover = await File(
            Uri.parse(link).toFilePath(),
          ).copy('${directory.path}/cover');
        } on Object {
          keptCover = null;
        }
      }
      if (!context.mounted) return;
      Navigator.of(context).pop();
      var undone = false;
      final restored = await saveMangaEdits(
        container,
        mangaId: source.id,
        currentMeta: meta,
        meta: reset,
        cover: hasCustomCover
            ? const CoverFromSource()
            : const CoverUnchanged(),
        // Undo may still put the photo back.
        keepPhotoFile: true,
      );
      if (!restored) {
        toast?.showError(failed);
        return;
      }
      toast?.showWithAction(
        restoredMsg,
        actionLabel: undoLabel,
        duration: const Duration(seconds: 8),
        onAction: () {
          undone = true;
          unawaited(
            saveMangaEdits(
              container,
              mangaId: source.id,
              currentMeta: const {},
              meta: {
                ...previous,
                photoCoverMetaKey: ?photo,
                if (link != null && keptCover == null)
                  MangaMetaKeys.customCover.key: link,
              },
              cover: keptCover == null
                  ? const CoverUnchanged()
                  : CoverFromFile(keptCover),
            ).then(
              (_) =>
                  refreshEditedViews(container, source.id, coverChanged: true),
            ),
          );
        },
      );
      if (photo != null) {
        unawaited(
          Future<void>.delayed(const Duration(seconds: 10), () async {
            if (!undone) await DeviceCovers.instance.remove(photo);
          }),
        );
      }
    }

    final libraryTags = ref.watch(
      libraryMangaListProvider.select(
        (list) => {
          for (final manga in list.value ?? const <MangaDto>[]) ...manga.genre,
        }.toList(),
      ),
    );
    final hiddenNow = [
      for (final genre in sourceGenres)
        if (!tags.value.any((t) => t.toLowerCase() == genre.toLowerCase()))
          genre,
    ];

    final saveButton = AppleGlassToolbarButton(
      id: 'manga-edit-save',
      symbol: 'checkmark',
      label: l10n.save,
      color: canSave ? context.colorScheme.primary : null,
      fallbackIcon: FluentIcons.checkmark_24_regular,
      onPressed: canSave ? save : null,
    );
    final closeButton = _CloseButton(onPressed: close);
    // On an iPad the tabs' own bar carries the title and the buttons.
    final topBar = showsMergedTopBar(context);

    return PopScope(
      canPop: !dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(close());
      },
      child: titleTopBarSlot(
        topBar: topBar,
        leading: closeButton,
        title: Text(l10n.editInfo),
        actions: [saveButton],
        child: Scaffold(
          appBar: topBar
              ? null
              : PreferredSize(
                  preferredSize: const Size.fromHeight(kToolbarHeight),
                  child: detailNavigationBar(
                    context,
                    (leading) => AppBar(
                      leading: leading,
                      title: Text(l10n.editInfo),
                      actions: [saveButton],
                    ),
                    back: closeButton,
                  ),
                ),
          body: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              0,
              8,
              0,
              MediaQuery.paddingOf(context).bottom + 24,
            ),
            children: [
              _CoverEditor(
                manga: source,
                draft: cover.value,
                hasCustom: hasCustomCover,
                onChanged: (next) => cover.value = next,
              ),
              SettingsGroupHeading(label: l10n.mangaEditTitle),
              SettingsGroupCard(
                children: [
                  _EditField(
                    controller: title,
                    label: l10n.mangaEditTitle,
                    sourceValue: source.title,
                    capitalization: TextCapitalization.words,
                    errorText: titleMissing
                        ? l10n.mangaEditTitleRequired
                        : null,
                  ),
                  _ChipListEditor(
                    label: l10n.mangaEditAltTitles,
                    addLabel: l10n.mangaEditAddAltTitle,
                    values: altTitles.value,
                    onChanged: (next) => altTitles.value = next,
                  ),
                ],
              ),
              SettingsGroupHeading(label: l10n.mangaEditAuthor),
              SettingsGroupCard(
                children: [
                  _EditField(
                    controller: author,
                    label: l10n.mangaEditAuthor,
                    sourceValue: source.author ?? '',
                    capitalization: TextCapitalization.words,
                  ),
                  _EditField(
                    controller: artist,
                    label: l10n.mangaEditArtist,
                    sourceValue: source.artist ?? '',
                    capitalization: TextCapitalization.words,
                  ),
                  _StatusField(
                    value: status.value,
                    sourceValue: source.status,
                    onChanged: (next) => status.value = next,
                  ),
                ],
              ),
              SettingsGroupHeading(label: l10n.mangaEditDescription),
              SettingsGroupCard(
                children: [
                  _EditField(
                    controller: description,
                    label: l10n.mangaEditDescription,
                    sourceValue: source.description ?? '',
                    multiline: true,
                  ),
                ],
              ),
              SettingsGroupHeading(label: l10n.tags),
              SettingsGroupCard(
                children: [
                  _ChipListEditor(
                    label: l10n.tags,
                    addLabel: l10n.addTag,
                    values: tags.value,
                    suggestions: libraryTags,
                    onChanged: (next) => tags.value = next,
                  ),
                  if (hiddenNow.isNotEmpty)
                    _RemovedGenres(
                      genres: hiddenNow,
                      onRestore: (genre) => tags.value = mergedTags(
                        genres: sourceGenres,
                        userTags: [...tags.value, genre],
                        hidden: [
                          for (final g in hiddenNow)
                            if (g != genre) g,
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 24),
              SettingsGroupCard(
                children: [
                  ListTile(
                    // iOS groups: red text alone, as Settings' own resets.
                    leading: settingsUseIOSGroups(context)
                        ? null
                        : Icon(
                            FluentIcons.arrow_reset_24_regular,
                            color: context.colorScheme.error,
                          ),
                    title: Text(
                      l10n.mangaEditRestoreAll,
                      style: TextStyle(color: context.colorScheme.error),
                    ),
                    enabled:
                        hasCustomCover ||
                        changedMeta(meta, sourceDataMeta()).isNotEmpty,
                    onTap: restoreAll,
                  ),
                ],
              ),
              const SizedBox(height: 24),
              FaqCard(
                items: [
                  (l10n.mangaEditFaqRefreshQ, l10n.mangaEditFaqRefreshA),
                  (l10n.mangaEditFaqTagsQ, l10n.mangaEditFaqTagsA),
                  (l10n.mangaEditFaqSyncQ, l10n.mangaEditFaqSyncA),
                  (l10n.mangaEditFaqPhotoQ, l10n.mangaEditFaqPhotoA),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final button = AppleGlassToolbarButton(
      id: 'manga-edit-close',
      symbol: 'xmark',
      label: context.l10n.close,
      fallbackIcon: FluentIcons.dismiss_24_regular,
      onPressed: onPressed,
    );
    if (!supportsAppleGlass(context)) return button;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: kAppleGlassBarInset),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        widthFactor: 1,
        child: button,
      ),
    );
  }
}

/// One text field, with the source's value under it and a reset button
/// once the reader changed it.
class _EditField extends StatelessWidget {
  const _EditField({
    required this.controller,
    required this.label,
    required this.sourceValue,
    this.capitalization = TextCapitalization.sentences,
    this.multiline = false,
    this.errorText,
  });

  final TextEditingController controller;
  final String label;
  final String sourceValue;
  final TextCapitalization capitalization;
  final bool multiline;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final typed = multiline
        ? controller.text.trimRight()
        : controller.text.trim();
    final original = multiline ? sourceValue.trimRight() : sourceValue.trim();
    final edited = typed != original;
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 4, 10),
      child: TextField(
        controller: controller,
        textCapitalization: capitalization,
        minLines: multiline ? 4 : 1,
        maxLines: multiline ? 12 : 3,
        keyboardType: multiline ? TextInputType.multiline : TextInputType.text,
        textInputAction: multiline
            ? TextInputAction.newline
            : TextInputAction.next,
        decoration: InputDecoration(
          labelText: label,
          border: InputBorder.none,
          errorText: errorText,
          // The source's value, so the reader sees what a reset brings back.
          helperText: !edited || errorText != null
              ? null
              : original.isEmpty
              ? l10n.mangaEditSourceEmpty
              : l10n.mangaEditFromSource(
                  original.length > 80
                      ? '${original.substring(0, 80)}…'
                      : original,
                ),
          helperMaxLines: 2,
          suffixIcon: edited
              ? IconButton(
                  tooltip: l10n.mangaEditUseSource,
                  icon: const Icon(FluentIcons.arrow_undo_24_regular),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    controller.text = sourceValue;
                  },
                )
              : null,
        ),
      ),
    );
  }
}

class _StatusField extends StatelessWidget {
  const _StatusField({
    required this.value,
    required this.sourceValue,
    required this.onChanged,
  });

  final Enum$MangaStatus value;
  final Enum$MangaStatus sourceValue;
  final ValueChanged<Enum$MangaStatus> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final shown = MangaStatus.fromJson(value.name);
    final edited = value != sourceValue;
    Future<void> pick() async {
      final next = await showAppBottomSheet<Enum$MangaStatus>(
        context: context,
        builder: (context) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppSheetHeader(title: l10n.mangaEditStatus),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: 8),
                children: [
                  for (final status in MangaStatus.values)
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                      ),
                      leading: Icon(status.icon, size: 22),
                      title: Text(status.toLocale(context)),
                      subtitle: status.title == sourceValue.name
                          ? Text(
                              l10n.mangaEditFromSource(
                                status.toLocale(context),
                              ),
                            )
                          : null,
                      trailing: status == shown
                          ? Icon(
                              FluentIcons.checkmark_24_regular,
                              color: context.colorScheme.primary,
                            )
                          : null,
                      onTap: () => Navigator.pop(
                        context,
                        Enum$MangaStatus.values.firstWhere(
                          (s) => s.name == status.title,
                          orElse: () => Enum$MangaStatus.UNKNOWN,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
      if (next != null) onChanged(next);
    }

    final undo = edited
        ? IconButton(
            tooltip: l10n.mangaEditUseSource,
            icon: const Icon(FluentIcons.arrow_undo_24_regular),
            onPressed: () => onChanged(sourceValue),
          )
        : null;
    if (settingsUseIOSGroups(context)) {
      // iOS Settings: the value in grey at the end of the row.
      return ListTile(
        title: Text(l10n.mangaEditStatus),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [?undo, SettingsValue(shown.toLocale(context))],
        ),
        onTap: pick,
      );
    }
    return ListTile(
      leading: Icon(shown.icon),
      title: Text(l10n.mangaEditStatus),
      subtitle: Text(shown.toLocale(context)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ?undo,
          const Icon(FluentIcons.chevron_right_24_regular, size: 18),
        ],
      ),
      onTap: pick,
    );
  }
}

/// Chips with a remove button and a field to add one more, with
/// suggestions from [suggestions] while typing.
class _ChipListEditor extends HookWidget {
  const _ChipListEditor({
    required this.label,
    required this.addLabel,
    required this.values,
    required this.onChanged,
    this.suggestions = const [],
  });

  final String label;
  final String addLabel;
  final List<String> values;
  final ValueChanged<List<String>> onChanged;
  final List<String> suggestions;

  @override
  Widget build(BuildContext context) {
    final controller = useTextEditingController();
    final focus = useFocusNode();
    void add(String raw) {
      final next = mergedTags(genres: values, userTags: [raw]);
      controller.clear();
      if (next.length != values.length) {
        HapticFeedback.selectionClick();
        onChanged(next);
      }
      // Stay in the field for the next one.
      focus.requestFocus();
    }

    final taken = {for (final value in values) value.toLowerCase()};
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (values.isNotEmpty) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                // The detail page's capsules, with × to take one off.
                for (final value in values)
                  SeriesGenreChip(
                    label: value,
                    trailingIcon: FluentIcons.dismiss_24_regular,
                    tooltip: context.l10n.delete,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      onChanged([
                        for (final v in values)
                          if (v != value) v,
                      ]);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 4),
          ],
          RawAutocomplete<String>(
            textEditingController: controller,
            focusNode: focus,
            optionsBuilder: (value) {
              final query = value.text.trim().toLowerCase();
              if (query.isEmpty || suggestions.isEmpty) return const [];
              return suggestions
                  .where(
                    (s) =>
                        s.toLowerCase().contains(query) &&
                        !taken.contains(s.toLowerCase()),
                  )
                  .take(6);
            },
            onSelected: add,
            fieldViewBuilder: (context, controller, focusNode, onSubmit) =>
                TextField(
                  controller: controller,
                  focusNode: focusNode,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    hintText: addLabel,
                    labelText: values.isEmpty ? label : null,
                    border: InputBorder.none,
                    prefixIcon: const Icon(
                      FluentIcons.add_24_regular,
                      size: 20,
                    ),
                  ),
                  onSubmitted: (text) {
                    if (text.trim().isNotEmpty) add(text);
                  },
                ),
            optionsViewBuilder: (context, onSelected, options) => Align(
              alignment: AlignmentDirectional.topStart,
              child: Material(
                elevation: 4,
                borderRadius: BorderRadius.circular(12),
                clipBehavior: Clip.antiAlias,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxHeight: 240,
                    maxWidth: 320,
                  ),
                  child: ListView(
                    padding: EdgeInsets.zero,
                    shrinkWrap: true,
                    children: [
                      for (final option in options)
                        ListTile(
                          dense: true,
                          leading: const Icon(
                            FluentIcons.tag_24_regular,
                            size: 18,
                          ),
                          title: Text(option),
                          onTap: () => onSelected(option),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Source genres the reader took off, each one tap from coming back.
class _RemovedGenres extends StatelessWidget {
  const _RemovedGenres({required this.genres, required this.onRestore});

  final List<String> genres;
  final ValueChanged<String> onRestore;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.mangaEditRemovedGenres,
          style: context.textTheme.labelMedium?.copyWith(
            color: context.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final genre in genres)
              SeriesGenreChip(
                label: genre,
                leadingIcon: FluentIcons.add_24_regular,
                muted: true,
                struck: true,
                onTap: () => onRestore(genre),
              ),
          ],
        ),
      ],
    ),
  );
}

/// The cover as it will save, and the ways to change it.
class _CoverEditor extends ConsumerWidget {
  const _CoverEditor({
    required this.manga,
    required this.draft,
    required this.hasCustom,
    required this.onChanged,
  });

  final MangaDto manga;
  final CoverDraft draft;
  final bool hasCustom;
  final ValueChanged<CoverDraft> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final toast = ref.read(toastProvider);
    final Widget image = switch (draft) {
      CoverFromFile(:final file) => Image.file(
        file,
        fit: BoxFit.cover,
        cacheWidth: 360,
        errorBuilder: (_, _, _) => const Icon(FluentIcons.image_off_24_regular),
      ),
      CoverFromLink(:final url) => ServerImage(imageUrl: url),
      CoverFromSource() => ServerImage(
        imageUrl: manga.thumbnailUrl ?? '',
        coverVersion: manga.thumbnailUrlLastFetched,
      ),
      CoverUnchanged() => ServerImage(
        imageUrl: manga.displayCoverUrl,
        fallbackImageUrl: manga.thumbnailUrl,
        coverVersion: manga.coverVersion,
        fallbackCoverVersion: manga.thumbnailUrlLastFetched,
      ),
    };
    final showsCustom = switch (draft) {
      CoverUnchanged() => hasCustom,
      CoverFromSource() => false,
      _ => true,
    };

    Future<void> pickFile(FileType type) async {
      try {
        final picked = await FilePicker.pickFile(
          type: type,
          allowedExtensions: type == FileType.custom
              ? const ['jpg', 'jpeg', 'png', 'webp', 'heic', 'heif', 'gif']
              : null,
          // Photos come back as JPEG at a size a cover needs.
          compressionQuality: type == FileType.image ? 85 : 0,
        );
        final path = picked?.path;
        if (path == null) return;
        onChanged(CoverFromFile(File(path)));
      } on Object {
        toast?.showError(l10n.mangaEditCoverFailed);
      }
    }

    Future<void> openMenu() async {
      final choice = await showAppBottomSheet<int>(
        context: context,
        builder: (context) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppSheetHeader(title: l10n.mangaEditChangeCover),
            for (final (index, icon, label) in [
              (
                0,
                FluentIcons.image_multiple_24_regular,
                l10n.mangaEditCoverPhotos,
              ),
              (1, FluentIcons.folder_24_regular, l10n.mangaEditCoverFiles),
              (2, FluentIcons.search_24_regular, l10n.mangaEditCoverSearch),
              if (showsCustom)
                (
                  3,
                  FluentIcons.arrow_reset_24_regular,
                  l10n.mangaEditCoverOriginal,
                ),
            ])
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                leading: Icon(icon, size: 22),
                title: Text(label),
                onTap: () => Navigator.pop(context, index),
              ),
            SizedBox(height: MediaQuery.paddingOf(context).bottom + 8),
          ],
        ),
      );
      if (!context.mounted) return;
      switch (choice) {
        case 0:
          await pickFile(FileType.image);
        case 1:
          await pickFile(FileType.custom);
        case 2:
          await showEditCoverPicker(
            context,
            ref,
            manga,
            onPick: (url) => onChanged(CoverFromLink(url)),
          );
        case 3:
          onChanged(
            hasCustom ? const CoverFromSource() : const CoverUnchanged(),
          );
      }
    }

    return Column(
      children: [
        Semantics(
          button: true,
          label: l10n.mangaEditChangeCover,
          child: GestureDetector(
            onTap: openMenu,
            child: Container(
              width: 128,
              height: 184,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: context.colorScheme.surfaceContainerHighest,
                boxShadow: [
                  BoxShadow(
                    color: context.colorScheme.shadow.withValues(alpha: .18),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: image,
            ),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.tonalIcon(
          onPressed: openMenu,
          style: FilledButton.styleFrom(
            shape: const StadiumBorder(),
            elevation: 0,
          ),
          icon: const Icon(FluentIcons.image_edit_24_regular, size: 18),
          label: Text(l10n.mangaEditChangeCover),
        ),
      ],
    );
  }
}
