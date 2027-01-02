// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../constants/enum.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../routes/router_config.dart';
import '../../utils/platform/platform_runtime.dart';
import '../../widgets/server_image.dart';
import '../history/data/history_repository.dart';
import '../history/domain/history_item.dart';
import '../history/presentation/history_controller.dart';
import '../history/presentation/widgets/history_item_tile.dart';
import '../library/presentation/library/controller/source_groups.dart';
import '../local_collection/data/local_collection_providers.dart';
import '../local_collection/data/local_history_bridge.dart';
import '../local_collection/data/local_library_bridge.dart';
import '../manga_book/presentation/manga_details/controller/series_chapters.dart';
import '../security/app_security.dart';
import 'reading_widget_preferences.dart';

const _channel = MethodChannel('kuchie/reading_widget');

/// Series shown at most: the medium widget has room for three, the large
/// one for six.
const readingWidgetItemCount = 3;
const readingWidgetLargeItemCount = 6;

/// Cover width sent to the widget, in pixels: sharp on the medium widget's
/// covers without a large file.
const _coverWidth = 240;

/// A widget tap: `kuchie://continue?mode=local&manga=1&chapter=2`.
bool isReadingWidgetLink(Uri uri) =>
    uri.scheme == 'kuchie' && uri.host == 'continue';

/// The latest widget tap, handled by [ReadingWidgetHost] once the app is up.
final readingWidgetLinkProvider = NotifierProvider<_PendingLink, Uri?>(
  _PendingLink.new,
);

class _PendingLink extends Notifier<Uri?> {
  @override
  Uri? build() => null;

  void open(Uri uri) => state = uri;

  void clear() => state = null;
}

/// What one widget row shows.
@immutable
class ReadingWidgetItem {
  const ReadingWidgetItem({
    required this.mangaId,
    required this.chapterId,
    required this.title,
    required this.chapter,
    required this.progress,
    required this.newChapters,
    required this.link,
    this.number,
    this.next = false,
  });

  final int mangaId;
  final int chapterId;
  final String title;
  final String chapter;

  /// How far into [chapter], from 0 to 1.
  final double progress;

  /// Already localized ("3 new"), or null when there are none.
  final String? newChapters;
  final String link;

  /// The chapter's number alone ("213", "12.5"), for the round Lock Screen
  /// widget; null when the source gives none.
  final String? number;

  /// The chapter is finished and a newer one waits: a tap opens it, as in
  /// History, so the widget says so.
  final bool next;

  Map<String, Object?> toJson() => {
    'id': mangaId,
    'title': title,
    'chapter': chapter,
    'progress': progress,
    'newChapters': newChapters,
    'link': link,
    'number': number,
    'next': next,
  };
}

/// "213" for 213.0, "12.5" for 12.5; null for a chapter without a number.
String? readingWidgetChapterNumber(double number) {
  if (number < 0 || !number.isFinite) return null;
  if (number == number.roundToDouble()) return '${number.round()}';
  return number
      .toStringAsFixed(2)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

/// The widget's data from History's newest series, one row each.
List<ReadingWidgetItem> readingWidgetItems(
  List<HistoryItemDto> history, {
  required bool local,
  required AppLocalizations l10n,
  String Function(HistoryItemDto item)? chapterName,
  int limit = readingWidgetItemCount,
  bool nextChapter = true,
}) {
  final seen = <int>{};
  final items = <ReadingWidgetItem>[];
  for (final item in history) {
    if (!seen.add(item.mangaId)) continue;
    final unread = item.manga.user.unreadCount;
    final completed = isHistoryChapterCompleted(item);
    final progress = completed
        ? 1.0
        : item.pageCount > 0
        ? (historyResumePage(item) / item.pageCount).clamp(0.0, 1.0)
        : 0.0;
    items.add(
      ReadingWidgetItem(
        mangaId: item.mangaId,
        chapterId: item.id,
        title: item.manga.displayTitle,
        chapter: chapterName?.call(item) ?? item.name,
        progress: progress,
        newChapters: unread > 0 ? l10n.readingWidgetNew(unread) : null,
        link: Uri(
          scheme: 'kuchie',
          host: 'continue',
          queryParameters: {
            'mode': local ? 'local' : 'server',
            'manga': '${item.mangaId}',
            'chapter': '${item.id}',
          },
        ).toString(),
        // Local chapters are files without a number; History gives them 0.
        number: local ? null : readingWidgetChapterNumber(item.chapterNumber),
        next: nextChapter && completed && unread > 0,
      ),
    );
    if (items.length >= limit) break;
  }
  return items;
}

/// Keeps the Home and Lock Screen widgets showing what was read last, and
/// opens the reader when one is tapped.
///
/// Costs nothing while no Kuchie widget is placed. With one, History's newest
/// rows are read again (Local: the catalog; Server: one small request) when
/// Kuchie goes to the background, shortly after it opens or comes back, and
/// after History changes, and sent only when they changed. Covers are made
/// small in the foreground and kept, as iOS allows no drawing in the
/// background.
class ReadingWidgetHost extends HookConsumerWidget {
  const ReadingWidgetHost({super.key, this.enabled = true});

  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final active = enabled && isMobileRuntime;
    final lastSent = useRef<String?>(null);
    final large = useRef(false);
    final covers = useRef(<ImageProvider, Uint8List>{});
    final busy = useRef(false);
    final again = useRef<bool?>(null);
    final inUse = useState(false);
    final later = useRef<Timer?>(null);

    Future<void> refresh({required bool background}) async {
      if (!active || l10n == null) return;
      if (busy.value) {
        // Once the current one is done; a background one wins.
        again.value = background || (again.value ?? false);
        return;
      }
      busy.value = true;
      // With a widget placed, iOS keeps Kuchie awake until 'update' or
      // 'done', so an update started on the way to the background finishes.
      var holding = false;
      try {
        final families =
            await _channel.invokeListMethod<String>('placedFamilies') ??
            const <String>[];
        holding = families.isNotEmpty;
        inUse.value = holding;
        large.value = families.contains('systemLarge');
        if (!holding || !context.mounted) return;
        // An unreachable server must not keep Kuchie awake until iOS ends
        // the background time; the widget keeps its last rows instead.
        final payload = await _payload(
          context,
          ref,
          l10n,
          covers: covers.value,
          background: background,
          large: large.value,
        ).timeout(const Duration(seconds: 12));
        if (payload == null || payload.json == lastSent.value) return;
        holding = false;
        await _channel.invokeMethod<bool>('update', {
          'json': payload.json,
          'covers': payload.covers,
        });
        lastSent.value = payload.json;
      } on MissingPluginException {
        // Builds without the widget extension.
      } catch (error) {
        debugPrint('Reading widget not updated: $error');
      } finally {
        busy.value = false;
        if (holding) {
          unawaited(_channel.invokeMethod<void>('done').catchError((_) {}));
        }
        if (again.value case final background?) {
          again.value = null;
          unawaited(refresh(background: background));
        }
      }
    }

    /// Soon, in the foreground, once for a burst of changes.
    void refreshSoon(Duration delay) {
      if (!active) return;
      later.value?.cancel();
      later.value = Timer(delay, () => unawaited(refresh(background: false)));
    }

    useOnAppLifecycleStateChange((_, state) {
      switch (state) {
        case AppLifecycleState.paused:
          later.value?.cancel();
          unawaited(refresh(background: true));
        case AppLifecycleState.resumed:
          // Covers the background update could not draw.
          refreshSoon(const Duration(seconds: 3));
        default:
      }
    });
    useEffect(() {
      // After launch settles, so opening Kuchie stays quick.
      refreshSoon(const Duration(seconds: 5));
      return () => later.value?.cancel();
    }, [active]);

    // Only with a widget placed, so nothing is loaded for it otherwise.
    if (active && inUse.value) {
      ref.listen(
        readingHistoryProvider(local: ref.watch(localLibraryActiveProvider)),
        (_, _) => refreshSoon(const Duration(seconds: 2)),
      );
    }
    // A changed look shows on the widget at once.
    ref
      ..listen(
        readingWidgetStyleKeyProvider,
        (_, _) => refreshSoon(Duration.zero),
      )
      ..listen(
        readingWidgetNextChapterProvider,
        (_, _) => refreshSoon(Duration.zero),
      );

    // A new lock empties the widget at once, and its end brings the covers
    // back while Kuchie can still draw them.
    useEffect(() {
      final security = AppSecurityPreferences.instance;
      final lock = Listenable.merge([security.appLock, security.secureScreen]);
      void changed() => refreshSoon(Duration.zero);
      lock.addListener(changed);
      return () => lock.removeListener(changed);
    }, [active]);

    // Handled after the build, as it clears the link.
    final handled = useRef<Uri?>(null);
    void handle(Uri? link) {
      if (link == null || !active || identical(link, handled.value)) return;
      handled.value = link;
      scheduleMicrotask(() {
        ref.read(readingWidgetLinkProvider.notifier).clear();
        unawaited(_open(ref, link));
      });
    }

    ref.listen(readingWidgetLinkProvider, (_, link) => handle(link));
    // A tap that launched Kuchie arrives before this is built.
    useEffect(() {
      handle(ref.read(readingWidgetLinkProvider));
      return null;
    }, [active]);

    return const SizedBox.shrink();
  }
}

/// The widget's rows and covers. [covers] keeps the small covers made so
/// far; in the [background] only those are used.
Future<({String json, Map<String, Uint8List> covers})?> _payload(
  BuildContext context,
  WidgetRef ref,
  AppLocalizations l10n, {
  required Map<ImageProvider, Uint8List> covers,
  required bool background,
  required bool large,
}) async {
  final security = AppSecurityPreferences.instance;
  await security.load();
  final labels = {
    'title': l10n.readingWidgetName,
    'description': l10n.readingWidgetDescription,
    'empty': l10n.readingWidgetEmpty,
    'locked': l10n.readingWidgetLocked,
    'next': l10n.readingWidgetNext,
  };
  final style =
      ref.read(readingWidgetStyleKeyProvider) ?? ReadingWidgetStyle.shelf;
  // App lock or a covered app switcher: no titles or covers on the Home or
  // Lock Screen either.
  if (security.appLock.value || security.secureScreen.value) {
    return (
      json: jsonEncode({'locked': true, 'labels': labels, 'items': []}),
      covers: const <String, Uint8List>{},
    );
  }

  // Read again each time: an open reader holds back History's reload, and
  // Server History is fetched once.
  final local = ref.read(localLibraryActiveProvider);
  final LocalHistoryIndex? index;
  final List<HistoryItemDto> history;
  if (local) {
    index = await readLocalHistoryIndex(
      await ref.read(localCollectionServicesProvider.future),
      ref.read(localChapterRegistryProvider),
    );
    history = index.items;
  } else {
    index = null;
    history = await ref
        .read(historyRepositoryProvider)
        .getReadingHistory(maxChapters: 40);
  }
  if (!context.mounted) return null;
  final items = readingWidgetItems(
    history,
    local: local,
    l10n: l10n,
    // Covers are only made for the rows a placed widget shows.
    limit: large ? readingWidgetLargeItemCount : readingWidgetItemCount,
    nextChapter: ref.read(readingWidgetNextChapterProvider) ?? true,
    chapterName: (item) => [
      item.name,
      ?ref
          .read(sourceGroupProvider(item.mangaId))
          ?.member(item.mangaId)
          ?.sourceName,
    ].join(' · '),
  );
  final sent = <String, Uint8List>{};
  final kept = <ImageProvider, Uint8List>{};
  for (final item in items) {
    final source = history.firstWhere((h) => h.mangaId == item.mangaId);
    final cover = _cover(ref, source, index);
    if (cover == null) continue;
    var bytes = covers[cover];
    if (bytes == null && !background) {
      bytes = await _coverPng(context, cover);
      if (!context.mounted) return null;
    }
    if (bytes == null) continue;
    sent['${item.mangaId}'] = bytes;
    kept[cover] = bytes;
  }
  // Only the covers in use stay in memory.
  covers
    ..clear()
    ..addAll(kept);
  return (
    json: jsonEncode({
      'locked': false,
      'style': style.name,
      'labels': labels,
      'items': [for (final item in items) item.toJson()],
      // Covers change without the rows changing (a refreshed cover).
      'covers': [for (final id in sent.keys) '$id:${sent[id]!.length}'],
    }),
    covers: sent,
  );
}

/// The series' cover as History shows it.
ImageProvider? _cover(
  WidgetRef ref,
  HistoryItemDto item,
  LocalHistoryIndex? index,
) {
  if (index != null) {
    final pageId = ref.read(seriesPageIdProvider(item.mangaId));
    final cover = index.covers[pageId] ?? index.covers[item.mangaId];
    if (cover != null) return cover;
  }
  return item.manga.displayCoverUrl.isEmpty
      ? null
      : serverPageImageProvider(
          ref,
          item.manga.displayCoverUrl,
          coverVersion: item.manga.coverVersion,
        );
}

/// [cover] made small and PNG-encoded; a long strip page keeps its top, in
/// a cover's shape. Foreground only: it draws.
Future<Uint8List?> _coverPng(BuildContext context, ImageProvider cover) async {
  final image = await _resolve(
    ResizeImage(cover, width: _coverWidth, allowUpscaling: false),
    createLocalImageConfiguration(context),
  );
  if (image == null) return null;
  ui.Image? cropped;
  try {
    final height = (image.width * 1.5).round();
    if (image.height > height) {
      final recorder = ui.PictureRecorder();
      final size = Rect.fromLTWH(
        0,
        0,
        image.width.toDouble(),
        height.toDouble(),
      );
      Canvas(recorder).drawImageRect(image, size, size, Paint());
      final picture = recorder.endRecording();
      try {
        cropped = await picture.toImage(image.width, height);
      } finally {
        picture.dispose();
      }
    }
    final data = await (cropped ?? image).toByteData(
      format: ui.ImageByteFormat.png,
    );
    return data?.buffer.asUint8List();
  } finally {
    cropped?.dispose();
    image.dispose();
  }
}

Future<ui.Image?> _resolve(ImageProvider provider, ImageConfiguration config) {
  final done = Completer<ui.Image?>();
  final stream = provider.resolve(config);
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (info, _) {
      stream.removeListener(listener);
      if (!done.isCompleted) done.complete(info.image.clone());
      info.dispose();
    },
    onError: (_, _) {
      stream.removeListener(listener);
      if (!done.isCompleted) done.complete(null);
    },
  );
  stream.addListener(listener);
  // A slow cover is left out rather than holding up the rows.
  return done.future.timeout(
    const Duration(seconds: 3),
    onTimeout: () {
      stream.removeListener(listener);
      return null;
    },
  );
}

/// Opens what a widget row points at, as History would. A row from the other
/// mode (Local vs Server) only opens Kuchie.
Future<void> _open(WidgetRef ref, Uri link) async {
  final local = ref.read(localLibraryActiveProvider);
  if (link.queryParameters['mode'] != (local ? 'local' : 'server')) return;
  final mangaId = int.tryParse(link.queryParameters['manga'] ?? '');
  final chapterId = int.tryParse(link.queryParameters['chapter'] ?? '');
  if (mangaId == null || chapterId == null) return;
  // Wait for the first screen, as a launch from the widget starts cold.
  await WidgetsBinding.instance.endOfFrame;
  final history = await ref
      .read(readingHistoryProvider(local: local).future)
      .catchError((Object _) => null);
  final context = rootNavigatorKey.currentContext;
  if (context == null || !context.mounted) return;
  final item = history?.where((h) => h.id == chapterId).firstOrNull;
  if (item != null) {
    navigateHistoryItemToReader(context, ref, item);
  } else {
    unawaited(MangaRoute(mangaId: mangaId).push<void>(context));
  }
}
