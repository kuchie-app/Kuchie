/// Page addresses that change from one visit to the next, mapped to a name
/// that stays. Local mode downloads an online chapter's pages into a new
/// temporary folder each time it opens, and a downloaded chapter's files
/// move with the app's container; page translations and cleaned pages are
/// kept under this name, so they are found again.
final pageCacheNames = <String, String>{};

/// The name [page]'s translation is kept under.
String pageCacheName(String page) => pageCacheNames[page] ?? page;

/// One name for page [index] of a Local chapter, read online or downloaded.
String localPageCacheName(String seriesId, String chapterId, int index) =>
    'kuchie-local:$seriesId/$chapterId#$index';
