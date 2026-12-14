import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/misc/toast/toast.dart';
import '../../../../../../utils/platform/platform_runtime.dart';
import '../../../../../../utils/source_page_url.dart';
import '../../../../../../widgets/in_app_web_view.dart';
import '../../../../../browse_center/presentation/source_manga_list/controller/source_manga_controller.dart';
import '../../../../../local_collection/data/local_manga_book_repository.dart';
import '../../../../../security/app_security.dart';
import '../../../../data/manga_book/manga_book_repository.dart';
import '../../../../domain/chapter/chapter_model.dart';
import '../../../../domain/manga/manga_model.dart';
import '../../../manga_details/server_web_url.dart';

/// A Local chapter's page on its source's site, as its extension builds it;
/// null in Server mode, where the chapter carries its own address.
final _localChapterPageProvider = FutureProvider.autoDispose
    .family<String?, int>((ref, chapterId) async {
      final repository = ref.watch(mangaBookRepositoryProvider);
      if (repository is! LocalMangaBookRepository) return null;
      return (await repository.chapterWebPage(chapterId))?.toString();
    });

/// The chapter's page on its source, for the web view and for sharing. A
/// chapter known only by an id leads to its series.
({String? link, String? serverWebView}) watchReaderChapterLink(
  WidgetRef ref, {
  required MangaDto manga,
  required ChapterDto chapter,
}) {
  final localPage = chapter.realUrl.isBlank
      ? ref.watch(_localChapterPageProvider(chapter.id)).value
      : null;
  final sourceId = manga.source?.id;
  final homeUrl = chapter.realUrl.isBlank && sourceId.isNotBlank
      ? ref.watch(sourceProvider(sourceId!)).value?.homeUrl
      : null;
  final link =
      localPage ??
      sourcePageUrl(
        realUrl: chapter.realUrl,
        url: chapter.url,
        homeUrl: homeUrl,
      ) ??
      sourcePageUrl(realUrl: manga.realUrl, url: manga.url, homeUrl: homeUrl);
  final serverMangaUrl = serverMangaWebUrl(ref, manga.id);
  return (
    link: link,
    serverWebView: serverMangaUrl == null
        ? null
        : serverWebViewLink(
            '${serverMangaUrl.substring(0, serverMangaUrl.lastIndexOf('/manga/'))}/api/v1',
            link,
          ),
  );
}

/// The Local chapter's own page, waiting for its extension when the reader
/// asks before it answered; null when it has none (the series page is used).
Future<String?> readLocalChapterPage(WidgetRef ref, ChapterDto chapter) async {
  if (chapter.realUrl.isNotBlank) return null;
  try {
    return await ref
        .read(_localChapterPageProvider(chapter.id).future)
        .timeout(const Duration(seconds: 10));
  } on Object {
    return null;
  }
}

Future<void> shareReaderChapterLink(
  BuildContext context,
  WidgetRef ref, {
  required String link,
  required String title,
}) async {
  if (!contentSharingAllowed(context)) return;
  if (kIsWeb || isDesktopPlatform) {
    await Clipboard.setData(ClipboardData(text: link));
    if (context.mounted) {
      ref.read(toastProvider)?.showCopied(link);
    }
  } else {
    await SharePlus.instance.share(
      ShareParams(uri: Uri.parse(link), title: title),
    );
  }
}
