// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:io';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart';
import 'package:gal/gal.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../constants/app_sizes.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/misc/toast/toast.dart';
import '../../../../widgets/cover_cache/cover_cache.dart';
import '../../../../widgets/ios/apple_glass_toolbar.dart';
import '../../../../widgets/server_image.dart';
import '../../../auth/data/auth_credentials_store.dart';
import '../../../offline/data/offline_download_providers.dart'
    show pageImageExt;
import '../../../security/app_security.dart';
import '../../domain/manga/manga_model.dart';
import '../manga_details/controller/manga_details_controller.dart';
import '../manga_details/widgets/edit_cover_picker.dart';
import 'manga_thumbnail_viewer.dart';

/// Opens the full cover. On a phone it grows out of the cover the reader
/// tapped ([from], the card's own context; [context] when left out) and
/// shrinks back into it on close.
void openCoverViewer(
  BuildContext context,
  MangaDto manga, {
  BuildContext? from,
}) {
  if (context.windowSizeClass == WindowSizeClass.compact) {
    final navigator = Navigator.of(context);
    Navigator.push(
      context,
      PageRouteBuilder(
        fullscreenDialog: true,
        opaque: false,
        transitionDuration: const Duration(milliseconds: 460),
        reverseTransitionDuration: const Duration(milliseconds: 360),
        pageBuilder: (_, animation, _) => MangaThumbnailViewer(
          manga: manga,
          animation: animation,
          origin: coverOrigin(from ?? context, navigator),
        ),
      ),
    );
    return;
  }
  showDialog<void>(
    context: context,
    builder: (_) => _CoverDialog(manga: manga),
  );
}

/// Where the tapped cover card sits in [navigator], inside the card's margin;
/// null when it is not laid out.
@visibleForTesting
Rect? coverOrigin(BuildContext card, NavigatorState navigator) {
  final box = card.findRenderObject();
  final page = navigator.context.findRenderObject();
  if (box is! RenderBox || !box.hasSize || page is! RenderBox) return null;
  final margin = (CardTheme.of(card).margin ?? const EdgeInsets.all(4)).resolve(
    Directionality.maybeOf(card) ?? TextDirection.ltr,
  );
  final rect = margin.deflateRect(Offset.zero & box.size);
  if (rect.isEmpty) return null;
  return MatrixUtils.transformRect(box.getTransformTo(page), rect);
}

bool _isShareSavePlatform() =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

/// Local mode keeps covers as `.img`, which other apps take for a disk image:
/// those go out as a copy named after what the bytes are.
@visibleForTesting
Future<File> shareableCover(File cover) async {
  if (p.extension(cover.path) != '.img') return cover;
  final bytes = await cover.readAsBytes();
  final folder = await getTemporaryDirectory();
  return File(
    p.join(folder.path, 'cover.${pageImageExt(null, bytes)}'),
  ).writeAsBytes(bytes, flush: true);
}

Future<File> _resolveCoverFile(
  WidgetRef ref,
  String imageUrl,
  String? coverVersion,
) async {
  final request = serverImageRequest(ref, imageUrl, coverVersion: coverVersion);
  if (request.localPath case final path?) return shareableCover(File(path));
  // Display covers always live in the cover cache, as ServerImage files them.
  return ref
      .read(coverCacheManagerProvider)
      .getSingleFile(
        request.fetchUrl,
        key: request.cacheKey,
        headers: request.headers ?? const {},
      )
      .catchError((Object err) async {
        if (coverVersion == null || coverVersion.isEmpty) throw err;
        final unversioned = serverImageRequest(ref, imageUrl);
        final cached = await ref
            .read(coverCacheManagerProvider)
            .getFileFromCache(unversioned.cacheKey);
        if (cached != null) return cached.file;
        throw err;
      });
}

Future<void> _shareCover(
  BuildContext context,
  WidgetRef ref,
  String imageUrl,
  String? coverVersion,
) async {
  if (!contentSharingAllowed(context)) return;
  final toast = ref.read(toastProvider);
  final errorMsg = context.l10n.errorSomethingWentWrong;
  final sessionCurrent = ref
      .read(authCredentialsStoreProvider.notifier)
      .captureSession();
  bool current() => context.mounted && sessionCurrent();
  try {
    final file = await _resolveCoverFile(ref, imageUrl, coverVersion);
    if (!current()) return;
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path)]));
  } catch (_) {
    if (current()) toast?.showError(errorMsg);
  }
}

Future<void> _saveCover(
  BuildContext context,
  WidgetRef ref,
  String imageUrl,
  String? coverVersion,
) async {
  final toast = ref.read(toastProvider);
  final errorMsg = context.l10n.errorSomethingWentWrong;
  final savedMsg = context.l10n.savedToGallery;
  final sessionCurrent = ref
      .read(authCredentialsStoreProvider.notifier)
      .captureSession();
  bool current() => context.mounted && sessionCurrent();
  try {
    final file = await _resolveCoverFile(ref, imageUrl, coverVersion);
    if (!current()) return;
    if (!await Gal.requestAccess()) {
      toast?.showError(errorMsg);
      return;
    }
    if (!current()) return;
    await Gal.putImage(file.path);
    toast?.show(savedMsg);
  } catch (_) {
    if (current()) toast?.showError(errorMsg);
  }
}

Future<void> _deleteCover(
  BuildContext context,
  WidgetRef ref,
  MangaDto manga,
  String previous,
) async {
  final container = ProviderScope.containerOf(context);
  final sessionCurrent = ref
      .read(authCredentialsStoreProvider.notifier)
      .captureSession();
  final updatedMsg = context.l10n.coverUpdated;
  final failedMsg = context.l10n.coverUpdateFailed;
  final undoLabel = context.l10n.undo;
  final cleared = await ref
      .read(mangaCustomCoverProvider(mangaId: manga.id).notifier)
      .clear();
  if (!context.mounted || !sessionCurrent()) return;
  if (!cleared) {
    ref.read(toastProvider)?.showError(failedMsg);
    return;
  }
  ref
      .read(toastProvider)
      ?.showWithAction(
        updatedMsg,
        actionLabel: undoLabel,
        overlayContext: context,
        onAction: () async {
          if (!sessionCurrent()) return;
          // Hold the auto-disposed notifier alive across the await.
          final keepAlive = container.listen(
            mangaCustomCoverProvider(mangaId: manga.id),
            (_, _) {},
          );
          final restored = await container
              .read(mangaCustomCoverProvider(mangaId: manga.id).notifier)
              .setCover(previous);
          keepAlive.close();
          if (!sessionCurrent()) return;
          if (!restored) container.read(toastProvider)?.showError(failedMsg);
        },
      );
}

List<Widget> coverShareSaveButtons(
  BuildContext context,
  WidgetRef ref,
  String imageUrl,
  String? coverVersion,
) {
  if (!_isShareSavePlatform()) return const [];
  return [
    TextButton.icon(
      onPressed: () => _shareCover(context, ref, imageUrl, coverVersion),
      icon: const Icon(FluentIcons.share_24_regular, size: 20),
      label: Text(context.l10n.share),
    ),
    TextButton.icon(
      onPressed: () => _saveCover(context, ref, imageUrl, coverVersion),
      icon: const Icon(FluentIcons.save_24_regular, size: 20),
      label: Text(context.l10n.save),
    ),
  ];
}

/// The cover's actions as the app's glass toolbar buttons, for the phone
/// viewer: close, share and save, and for a series in the library edit and
/// (with a custom cover) delete.
List<AppleGlassToolbarAction> coverGlassActions(
  BuildContext context,
  WidgetRef ref,
  MangaDto manga, {
  required String imageUrl,
  required String? coverVersion,
  required String? custom,
  required VoidCallback onClose,
}) {
  final hasCustom = custom != null && custom.isNotEmpty;
  return [
    AppleGlassToolbarAction(
      id: 'cover-close',
      symbol: 'xmark',
      label: context.l10n.close,
      fallbackIcon: FluentIcons.dismiss_24_regular,
      onPressed: onClose,
    ),
    if (_isShareSavePlatform()) ...[
      AppleGlassToolbarAction(
        id: 'cover-share',
        symbol: 'square.and.arrow.up',
        label: context.l10n.share,
        fallbackIcon: FluentIcons.share_24_regular,
        onPressed: () => _shareCover(context, ref, imageUrl, coverVersion),
      ),
      AppleGlassToolbarAction(
        id: 'cover-save',
        symbol: 'square.and.arrow.down',
        label: context.l10n.save,
        fallbackIcon: FluentIcons.save_24_regular,
        onPressed: () => _saveCover(context, ref, imageUrl, coverVersion),
      ),
    ],
    if (manga.user.inLibrary)
      AppleGlassToolbarAction(
        id: 'cover-edit',
        symbol: 'pencil',
        label: context.l10n.editCover,
        fallbackIcon: FluentIcons.edit_24_regular,
        onPressed: () => showEditCoverPicker(context, ref, manga),
      ),
    if (manga.user.inLibrary && hasCustom)
      AppleGlassToolbarAction(
        id: 'cover-delete',
        symbol: 'trash',
        label: context.l10n.delete,
        fallbackIcon: FluentIcons.delete_24_regular,
        onPressed: () => _deleteCover(context, ref, manga, custom),
      ),
  ];
}

Widget coverEditButton(BuildContext context, WidgetRef ref, MangaDto manga) =>
    TextButton.icon(
      onPressed: () => showEditCoverPicker(context, ref, manga),
      icon: const Icon(FluentIcons.edit_24_regular, size: 20),
      label: Text(context.l10n.editCover),
    );

Widget coverDeleteButton(
  BuildContext context,
  WidgetRef ref,
  MangaDto manga,
  String custom,
) => TextButton.icon(
  onPressed: () => _deleteCover(context, ref, manga, custom),
  icon: const Icon(FluentIcons.delete_24_regular, size: 20),
  label: Text(context.l10n.delete),
);

class _CoverDialog extends ConsumerWidget {
  const _CoverDialog({required this.manga});

  final MangaDto manga;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final customCover = ref.watch(mangaCustomCoverProvider(mangaId: manga.id));
    final custom = customCover?.trim();
    final hasCustom = custom != null && custom.isNotEmpty;
    final imageUrl = hasCustom ? custom : manga.thumbnailUrl ?? '';
    final coverVersion = hasCustom ? null : manga.thumbnailUrlLastFetched;

    return Dialog(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * 0.8,
                ),
                child: ClipRRect(
                  borderRadius: KBorderRadius.r12.radius,
                  child: ServerImage(
                    imageUrl: imageUrl,
                    fallbackImageUrl: manga.thumbnailUrl,
                    coverVersion: coverVersion,
                    fallbackCoverVersion: manga.thumbnailUrlLastFetched,
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ...coverShareSaveButtons(context, ref, imageUrl, coverVersion),
                if (manga.user.inLibrary) coverEditButton(context, ref, manga),
                if (manga.user.inLibrary && custom != null && custom.isNotEmpty)
                  coverDeleteButton(context, ref, manga, custom),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
