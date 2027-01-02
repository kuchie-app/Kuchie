// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';
import 'enum.dart';

/// Preference keys; each value's type argument is the type of its default.
enum DBKeys<T> {
  serverUrl('http://127.0.0.1'),
  // External address; serverUrl holds the currently selected endpoint.
  serverExternalUrl(null),
  serverLanUrl(null),
  serverPort(4567),
  serverPortToggle(true),
  onboardingComplete(false),
  sourceLanguageFilter(["all", "lastUsed", "en", "localsourcelang"]),
  // Source ids in descending migration priority.
  migrationTargetSources(<String>[]),
  migrationSourceSort(MigrationSourceSort.alphabetical),
  migrationSourceAscending(true),
  migrationSourceObsoleteOnly(false),
  extensionLanguageFilter(["installed", "update", "en", "all"]),
  sourceLastUsed(null),
  sourceRecentIds(<String>[]),
  // The sources' own numbers, as pinned sources are listed; the same in Local
  // and Server mode.
  sourcePinnedOrder(<String>[]),
  // Fresh installs are seeded dark by seedFirstRunPreferences.
  themeMode(ThemeMode.system),
  isTrueBlack(null),
  animationsMode(AnimationsMode.automatic),
  // Null follows the device: on when it renders glass smoothly.
  liquidGlass(null),
  authType(AuthType.none),
  basicCredentials(null),
  authUsername(null),
  // Blocks reuse of credentials left behind by a refused secure-storage delete.
  authCredentialsInvalidated(false),
  readerMode(ReaderMode.defaultReader),
  readerPadding(0.0),
  // Compensates for Flutter Linux's 53 px mouse-wheel step.
  readerMouseScrollSpeed(1.7),
  // Migration source for per-viewer navigation keys; not read directly.
  readerNavigationLayout(ReaderNavigationLayout.defaultNavigation),
  invertTap(false),
  quickSearchToggle(true),
  swipeToggle(true),
  lastPageSwipeEnabled(false),
  showNSFW(true),
  showRecommendations(true),
  recommendsInOverflow(false),
  // Provider keys the user turned off; every source is on by default.
  disabledRecommendationSources(<String>[]),
  mangaThumbnailBackdrop(null),
  downloadedBadge(true),
  onDeviceBadge(false),
  unreadBadgeMode(UnreadBadgeMode.count),
  readProgressBar(false),
  languageBadge(false),
  sourceBadge(false),
  sourcesBadge(false),
  libraryGridStyle(LibraryGridStyle.uniform),
  outlineOnCovers(false),
  // Persist LibraryBadge ids; badgeRightSide assigns physical top-right placement.
  badgeOrder(<String>[]),
  badgeRightSide(<String>['onDevice', 'language', 'source']),
  limitTitleLines(true),
  listScale(1.0),
  libraryGroupStyle(LibraryGroupStyle.tabs),
  showContinueReadingButton(false),
  // -1 asks for a category; 0 is uncategorized; positive values are category ids.
  libraryDefaultCategory(-1),
  // Null follows the device locale, falling back to English.
  l10n(null),
  mangaFilterDownloaded(null),
  mangaFilterOffline(null),
  mangaFilterUnread(null),
  mangaFilterCompleted(null),
  mangaFilterStarted(null),
  mangaFilterBookmarked(null),
  chapterFilterDownloaded(null),
  chapterFilterUnread(null),
  chapterFilterBookmarked(null),
  updatesFilterDownloaded(null),
  updatesFilterUnread(null),
  updatesFilterStarted(null),
  updatesFilterBookmarked(null),
  updatesGroupingMode(null),
  updatesDisplayMode(null),
  upcomingView(null),
  upcomingShowPastReleases(true),
  mangaSort(MangaSort.lastRead),
  // asc=true, dsc=false.
  mangaSortDirection(false),
  chapterSort(ChapterSort.source),
  chapterSortDirection(false), // asc=true, dsc=false
  chapterDisplay(ChapterDisplay.sourceTitle),
  libraryDisplayMode(DisplayMode.grid),
  sourceDisplayMode(DisplayMode.grid),
  globalSearchSourceFilter(GlobalSearchSourceFilter.pinned),
  gridMangaCoverMinWidth(128.0),
  readerOverlay(false),
  volumeTap(false),
  volumeTapInvert(false),
  keepScreenOn(false),
  // Reader page translation: on or off, and the language to translate to
  // (null follows the app language).
  pageTranslation(false),
  pageTranslationTarget(null),
  pageTranslationSource(null),
  // Which translator: 'apple' (Apple Translation), 'google' (Google Cloud)
  // or 'ai' (AI Translate).
  pageTranslationEngine(null),
  // Clean translation: erase the original text and letter the translation
  // in its place (Google Cloud and AI Translate only).
  pageTranslationClean(false),
  // The drawing model clean translation uses: 'migan' (the default) or
  // 'lama'.
  pageTranslationCleanModel(null),
  // What translates after Google Cloud Vision reads: 'nmt' (Cloud
  // Translation, the default), 'llm' (Translation LLM) or 'ai' (AI
  // Translate), and the Google Cloud project Translation LLM runs in.
  googleCloudTranslator(null),
  googleCloudProject(null),
  // AI Translate's connection; the API key lives in the keychain.
  aiTranslateProvider(null),
  aiTranslateBaseUrl(null),
  aiTranslateModel(null),
  aiTranslateInstructions(null),
  hideEmptyCategory(false),
  showUpdateProgressBanner(true),
  sidebarExpanded(true),
  refreshChaptersFromSource(true),
  pinchToZoom(true),
  readerIgnoreSafeArea(true),
  appTheme(AppTheme.indigoNight),
  customThemeColor(0xFF7C7BFF),
  historyEnabled(true),
  historyRetentionDays(90),
  // Keep synchronized with TimeoutConstants.requestTimeoutDefaultMs.
  serverRequestTimeout(30000), // milliseconds
  autoRefreshOnTimeout(true),
  autoRefreshRetryDelay(1000), // milliseconds
  offlineTimeEvictEnabled(false),
  offlineKeepDays(30),
  offlineStorageCapEnabled(false),
  offlineStorageCapMb(2000),
  // Low concurrency avoids saturating self-hosted servers.
  offlineDownloadConcurrency(2),
  downloadOnlyOverWifi(true),
  onlyMyDownloads(true),
  // Persist explicit device-download pauses across restarts.
  offlineDownloadsPaused(false),
  offlineDownloadsStalled(null),
  offlineCatalogServerId(null),
  // Newest processed chapter fetchedAt, in epoch seconds.
  offlineCatchUpWatermark(0),
  // Persist pending device pulls because the watermark already passed their chapters.
  offlineCatchUpAwaitingPull(null),
  offlineLastServerId(null),
  offlineLastServerAddress(null),
  offlineServerMismatchDismissedList(null),
  notificationsNewChaptersEnabled(false),
  notificationsDownloadsEnabled(true),
  notificationsCheckIntervalHours(6),
  notificationsWifiOnly(true),
  notificationsChargingOnly(false),
  notificationsHideContent(false),
  notificationsCategoriesInclude(null),
  notificationsCategoriesExclude(null),
  notificationsAppUpdatesEnabled(false),
  notificationsExtensionUpdatesEnabled(false),
  // Device-only deletion: 0=off, 1=just read, 2..5=Nth chapter behind.
  localDeleteWhileReading(0),
  localDeleteManuallyMarkedRead(false),
  localDeleteWithBookmark(false),
  // Reconciles missing device copies within the slots-1 recently read protection window.
  localDownloadProtectionWindow(false),
  // Applies only to phones.
  forcePortrait(false),
  // Android only: asks for the screen's fastest rate.
  highestRefreshRate(false),
  // '' follows the app language's own date; else an intl pattern.
  dateFormat(''),
  // Today / Yesterday / N days ago before switching to the date.
  relativeTimestamps(true),
  dismissedUpdateVersion(''),
  lastSeenServerVersion(''),
  webUIVersion(null),
  basicAuthDeprecationLastShown('{}'),
  updateProgressAfterReading(true),
  updateProgressManualMarkRead(true),
  // 0 selects automatic columns using gridMangaCoverMinWidth.
  libraryPortraitColumns(0),
  libraryLandscapeColumns(0),
  // Hides only the tab bar; pages remain swipeable.
  categoryTabs(true),
  // Section headers: true uses one continuous scroll; false uses a page per section.
  sectionHeadersShowAllCategories(false),
  showHiddenCategories(false),
  showEmptyCategoriesSearch(true),
  categoryNumberOfItems(false),
  libraryPersistentSearchBar(false),
  // 0=category, 1=source, 2=status, 3=track status, 4=ungrouped.
  libraryGroupType(0),
  mangaFilterLewd(null),
  // 0 disables the minimum-rating filter.
  mangaFilterMinRating(0),
  filterCategories(false),
  filterCategoriesInclude(<String>[]),
  filterCategoriesExclude(<String>[]),
  filterTags(false),
  filterTagsInclude(<String>[]),
  filterTagsExclude(<String>[]),
  librarySortRandomSeed(0),
  libraryPerCategorySettings(false),
  // Description substring matching adds an O(n²) duplicate scan.
  libraryDuplicatesCheckDescription(false),
  forceHorizontalSeekbar(null),
  leftHandedVerticalSeekbar(false),
  doubleTapToZoom(true),
  disableZoomOut(false),
  disableZoomIn(false),
  // Unset per-viewer zoom keys fall back to the legacy global values above.
  pagedDoubleTapToZoom(true),
  pagedPinchToZoom(true),
  pagedDisableZoomOut(false),
  longStripDoubleTapToZoom(true),
  longStripPinchToZoom(true),
  longStripDisableZoomOut(false),
  chapterSwipeToLeft(ChapterSwipeAction.toggleBookmark),
  chapterSwipeToRight(ChapterSwipeAction.toggleRead),
  // Applies tag/source-based webtoon detection only to series in Default mode.
  autoWebtoonMode(true),
  readerOrientation(ReaderOrientation.defaultRotation),
  // Null preserves fallback to the legacy invertTap bool.
  readerTapInvert(null),
  imageScaleType(ImageScaleType.fitScreen),
  zoomStart(ZoomStart.automatic),
  pageLayout(PageLayout.automatic),
  centerMarginType(CenterMarginType.none),
  landscapeZoom(true),
  navigateToPan(true),
  invertDoublePages(false),
  offsetDoublePages(false),
  cropBorders(false),
  splitTallImages(true),
  smallerTapZones(false),
  // Seeded from the global navigation keys on upgrade.
  pagedNavigationLayout(ReaderNavigationLayout.defaultNavigation),
  longStripNavigationLayout(ReaderNavigationLayout.defaultNavigation),
  pagedTapInvert(TapInvert.none),
  longStripTapInvert(TapInvert.none),
  showTapZonesOverlay(false),
  // One-time tap-zone preview; clears itself after display.
  tapZonesOverlayUnseen(true),
  animatePageTransitions(true),
  dualPageSplitPaged(false),
  dualPageInvertPaged(false),
  rotateWidePages(false),
  rotateWideInvert(false),
  trueDualPageSpread(false),
  webtoonScaleType(WebtoonScaleType.fitScreen),
  longStripWidthLimitUsePixels(false),
  longStripWidthLimitPercent(100),
  longStripWidthLimitPx(800),
  cropBordersWebtoon(false),
  smoothAutoScroll(true),
  readerScrollAmount(ReaderScrollAmount.large),
  autoScrollIntervalSeconds(3),
  autoAdvanceIntervalSeconds(5),
  readerBackgroundColor(ReaderBackgroundColor.black),
  showPageNumber(true),
  landscapeVerticalSeekbar(false),
  readerFullscreen(true),
  drawUnderCutout(true),
  readWithLongTap(true),
  holdToScroll(false),
  scrollIndicator(false),
  pageTurnAnimation(PageTurnAnimation.slide),
  readerSwipeBack(ReaderSwipeBack.always),
  readerToolbarStyle(ReaderToolbarStyle.classic),
  // Button names with their slots; see ReaderToolbarButton. Null until the
  // Custom toolbar is saved, which means the standard one.
  readerToolbarButtons(null),
  skipDuplicateChapters(true),
  floatingStartButton(false),
  // Side padding per viewer and orientation, seeded from readerPadding.
  pagedPaddingPortrait(null),
  pagedPaddingLandscape(null),
  webtoonPaddingPortrait(null),
  webtoonPaddingLandscape(null),
  alwaysShowChapterTransition(true),
  recommendAfterLastChapter(true),
  flashOnPageChange(false),
  // Slider ticks represent 100 ms.
  flashDuration(1),
  flashPageInterval(1),
  // Pages after the one on screen loaded (and translated) ahead, 1..15.
  readerPagesAhead(6),
  flashColor(FlashColor.black),
  // Auto sharpens only pages drawn larger than their own pixels.
  pageSharpen(PageSharpen.auto),
  customBrightness(false),
  // Negative values dim with an overlay; positive values require native window brightness.
  customBrightnessValue(0),
  customColorFilter(false),
  // Packed ARGB int.
  colorFilterValue(0),
  colorFilterBlendMode(ColorFilterBlendMode.defaultBlend),
  grayscale(false),
  invertedColors(false),
  // Continue reading widget.
  readingWidgetStyle(ReadingWidgetStyle.shelf),
  readingWidgetNextChapter(true),
  // The text of books, in points.
  bookFontSize(19),
  bookFont(BookFont.book),
  bookSpacing(BookSpacing.normal),
  // Null follows the app: white, dark or black.
  bookPaper(null),
  // Scrolls through a chapter instead of turning pages.
  bookScroll(false);

  const DBKeys(this.initial);

  final T initial;
}
