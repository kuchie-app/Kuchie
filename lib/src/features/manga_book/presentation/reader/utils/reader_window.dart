// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../../../constants/db_keys.dart';
import '../../../../../constants/enum.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/motion/after_transition.dart';
import '../../../../history/presentation/history_controller.dart';
import '../../../../library/presentation/library/controller/library_controller.dart';
import '../../../../library/presentation/library/controller/library_manga_list.dart';
import '../../../../local_collection/data/local_library_bridge.dart';
import '../../../../local_collection/data/local_reading_stats.dart';
import '../../../../settings/presentation/general/widgets/force_portrait_tile.dart';
import '../../../../settings/presentation/incognito/incognito_mode.dart';
import '../../../../settings/presentation/reader/widgets/reader_general_prefs/reader_general_prefs.dart';
import '../../../../settings/presentation/reader/widgets/reader_keep_screen_on_tile/reader_keep_screen_on_tile.dart';
import '../../../../settings/presentation/reader/widgets/reader_orientation/reader_orientation.dart';
import '../../manga_details/controller/manga_details_controller.dart';
import '../controller/display_cutout.dart';
import '../controller/reader_controller.dart';
import '../widgets/chrome/reader_chrome.dart';
import 'reader_hold.dart';

final _hiddenBars = ReaderHold();
final _cutout = ReaderHold();
final _rotation = ReaderHold();
final _awake = ReaderHold();

void showSystemBars() => unawaited(
  SystemChrome.setEnabledSystemUIMode(
    SystemUiMode.manual,
    overlays: SystemUiOverlay.values,
  ),
);

/// The screen while a reader is open, whatever it reads: full screen, the
/// cutout, the rotation once [loaded], and staying awake.
void useReaderWindow(WidgetRef ref, {required bool loaded}) {
  useEffect(() {
    final fullscreen =
        ref.read(readerFullscreenProvider) ?? DBKeys.readerFullscreen.initial;
    SystemChrome.setEnabledSystemUIMode(
      hiddenChromeUiMode(fullscreen: fullscreen),
    );
    // Not every way out is a pop: a tapped notification replaces the page.
    return _hiddenBars.take(showSystemBars);
  }, []);

  final underCutout =
      ref.watch(drawUnderCutoutProvider) ?? DBKeys.drawUnderCutout.initial;
  useEffect(() {
    setDrawUnderCutout(underCutout);
    return _cutout.take(() => setDrawUnderCutout(false));
  }, [underCutout]);

  // Apply the app-wide rotation once the series loads; Default leaves the platform unchanged.
  final readerOrientation = !loaded
      ? null
      : ref.watch(readerOrientationKeyProvider) ??
            ReaderOrientation.defaultRotation;
  useEffect(() {
    final lock = readerOrientation?.deviceOrientations;
    if (lock == null) return null;
    SystemChrome.setPreferredOrientations(lock);
    final forcePortrait = ref.read(forcePortraitProvider).ifNull();
    return _rotation.take(() => applyForcePortrait(forcePortrait));
  }, [readerOrientation]);

  // Release only a wakelock acquired by this reader; ignore platform transition errors.
  final keepScreenOn = ref.watch(keepScreenOnProvider).ifNull(false);
  useEffect(() {
    if (!keepScreenOn) return null;
    WakelockPlus.enable().ignore();
    return _awake.take(() => WakelockPlus.disable().ignore());
  }, [keepScreenOn]);
}

/// Reading time for Reading Insights, shared with the Local collection.
/// Counted under [mangaId], once its [title] is known.
void useReadingTime(
  BuildContext context,
  WidgetRef ref, {
  required int mangaId,
  required String? title,
  required String? cover,
}) {
  final container = ProviderScope.containerOf(context, listen: false);
  final incognito = ref.watch(incognitoModeProvider);
  final titled = useRef<(String, String?)?>(null);
  if (title != null) titled.value = (title, cover);
  final reading = useMemoized(() => Stopwatch()..start());
  void record() {
    final elapsed = reading.elapsed;
    reading.reset();
    final series = titled.value;
    if (incognito || series == null) return;
    unawaited(
      LocalReadingStats.instance.add(
        // Local mode keeps time by the series' own id, as before.
        localReadingKey(container, mangaId) ?? serverReadingKey(mangaId),
        series.$1,
        elapsed,
        cover: series.$2,
      ),
    );
  }

  useOnAppLifecycleStateChange((_, state) {
    if (state == AppLifecycleState.resumed) {
      reading.start();
    } else if (state == AppLifecycleState.hidden) {
      record();
      reading.stop();
    }
  });
  useEffect(() => record, const []);
}

/// Loads again what shows how far a chapter was read, once the reader has
/// slid away: in the next frame it rebuilt the series page while that slid
/// back in.
void refreshAfterReading(
  ProviderContainer container, {
  required int chapterId,
  required Iterable<int> mangaIds,
}) => runAfterAnimations(() {
  container.invalidate(chapterProvider(chapterId: chapterId));
  for (final id in mangaIds) {
    container.invalidate(mangaChapterListProvider(mangaId: id));
  }
  container.invalidate(readingHistoryProvider);
  container.invalidate(libraryMangaListProvider);
  container.invalidate(categoryMangaListProvider);
});
