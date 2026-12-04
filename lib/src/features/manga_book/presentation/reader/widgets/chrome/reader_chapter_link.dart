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
import '../../../../../security/app_security.dart';
import '../../../../domain/chapter/chapter_model.dart';
import '../../../../domain/manga/manga_model.dart';
import '../../../manga_details/server_web_url.dart';

/// The chapter's page on its source, for the web view and for sharing. A
/// chapter known only by an id leads to its series.
({String? link, String? serverWebView}) watchReaderChapterLink(
  WidgetRef ref, {
  required MangaDto manga,
  required ChapterDto chapter,
}) {
  final sourceId = manga.source?.id;
  final homeUrl = chapter.realUrl.isBlank && sourceId.isNotBlank
      ? ref.watch(sourceProvider(sourceId!)).value?.homeUrl
      : null;
  final link =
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
      ref.read(toastProvider)?.show(context.l10n.copiedToClipboard);
    }
  } else {
    await SharePlus.instance.share(
      ShareParams(uri: Uri.parse(link), title: title),
    );
  }
}
