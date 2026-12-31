// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';

import 'package:freezed_annotation/freezed_annotation.dart';

import '../../../../constants/enum.dart';
import '../../../../utils/webui_meta/webui_meta_codec.dart';
import '../../../library/domain/library_search_query.dart';
import 'device_covers.dart';
import 'graphql/__generated__/fragment.graphql.dart';
import 'manga_edits.dart';

part 'manga_model.freezed.dart';
part 'manga_model.g.dart';

typedef MangaDto = Fragment$MangaDto;

typedef MangaBaseDto = Fragment$MangaBaseDto;

extension LastReadChapterProgress on Fragment$MangaDto$user$lastReadChapter {
  bool get hasReadingProgress =>
      user.isRead || user.lastPageRead > 0 || user.lastReadAt != '0';
}

final _editedRows = Expando<MangaDto>('editedRows');
final _sourceRows = Expando<MangaDto>('sourceRows');

extension MangaExtensions on MangaDto {
  Map<String, String> get metaMap => {for (final m in meta) m.key: m.value};

  MangaEdits get edits => MangaEdits.fromMeta(metaMap);

  /// The series as the reader edited it: their title, author, artist,
  /// description and status over the source's, and one tag list of genres
  /// and their own tags. Returns this when nothing is edited.
  // Cached per row, so the same row always gives the same object and widgets
  // keyed on it don't rebuild for nothing.
  MangaDto withEdits() {
    if (_sourceRows[this] != null) return this;
    return _editedRows[this] ??= () {
      final edited = _applyEdits();
      if (!identical(edited, this)) _sourceRows[edited] = this;
      return edited;
    }();
  }

  /// The row as the source gave it, before [withEdits].
  MangaDto get sourceRow => _sourceRows[this] ?? this;

  /// This row with [values] written into its meta: a value sets its key,
  /// null removes it.
  MangaDto withMeta(Map<String, String?> values) => copyWith(
    meta: [
      for (final entry in meta)
        if (!values.containsKey(entry.key)) entry,
      for (final MapEntry(:key, :value) in values.entries)
        if (value != null) Fragment$MangaDto$meta(key: key, value: value),
    ],
  );

  MangaDto _applyEdits() {
    final map = metaMap;
    final edits = MangaEdits.fromMeta(map);
    final userTags = decodeTagList(map[userTagsMetaKey]) ?? const [];
    if (edits.isEmpty && userTags.isEmpty) return this;
    return copyWith(
      title: edits.title ?? title,
      author: edits.author ?? author,
      artist: edits.artist ?? artist,
      description: edits.description ?? description,
      status: edits.status ?? status,
      genre: mergedTags(
        genres: genre,
        userTags: userTags,
        hidden: edits.hiddenGenres,
      ),
    );
  }

  /// The reader's alternative titles, for search.
  List<String> get altTitles => edits.altTitles ?? const [];

  /// PDFs, books and documents of the reader's own. Their titles can be
  /// private, so no site is asked about them.
  bool get isDocument => meta.any((entry) => entry.key == documentMetaKey);

  /// Which way an imported comic says its pages turn; null when it doesn't.
  bool? get readsRightToLeft => switch (metaMap[rightToLeftMetaKey]) {
    'true' => true,
    'false' => false,
    _ => null,
  };

  MangaMeta get metaData => MangaMeta.fromJson({
    for (final metaItem in meta) metaItem.key: metaItem.value,
  });

  int get readChapterCount => chapters.totalCount - user.unreadCount;

  String? get webUiNotes =>
      readWebUiValue({for (final m in meta) m.key: m.value}, 'notes');

  String get displayCoverUrl => resolveDisplayCover(
    thumbnailUrl: thumbnailUrl,
    meta: meta.map((m) => (key: m.key, value: m.value)),
  );

  /// Version for the server cover cache key; null for custom covers, which key by URL or path.
  String? get coverVersion =>
      displayCoverUrl == thumbnailUrl ? thumbnailUrlLastFetched : null;

  /// Suwayomi Local source ID "0" already holds server files, so server downloads do not apply.
  bool get isLocalSource => sourceId == '0';

  /// Matches the library search DSL; list filtering should parse the query once.
  bool query([String? query]) =>
      LibrarySearchQuery.parse(query).matches(filterFields());

  /// [trackerNames] resolves `tracked:<service>`; an empty map supports only the boolean tracked: form.
  LibraryFilterFields filterFields([Map<int, String> trackerNames = const {}]) {
    final m = metaData;
    return LibraryFilterFields(
      title: title,
      altTitles: altTitles,
      author: author,
      artist: artist,
      sourceId: sourceId,
      description: description,
      genres: genre.toList(),
      unreadCount: user.unreadCount,
      downloadCount: user.downloadCount,
      rating: m.rating,
      userTags: m.userTags ?? const [],
      status: status.name,
      sourceName: source?.displayName ?? source?.name,
      trackers: {
        for (final r in trackRecords.nodes)
          if (trackerNames[r.trackerId] case final name?) name.toLowerCase(),
      },
    );
  }
}

@freezed
abstract class MangaMeta with _$MangaMeta {
  factory MangaMeta({
    @JsonKey(
      name: "flutter_readerNavigationLayoutInvert",
      fromJson: MangaMeta.fromJsonToBool,
    )
    bool? invertTap,
    @JsonKey(name: "flutter_readerNavigationLayout")
    ReaderNavigationLayout? readerNavigationLayout,
    @JsonKey(name: "flutter_readerMode") ReaderMode? readerMode,
    @JsonKey(
      name: "flutter_readerPadding",
      fromJson: MangaMeta.fromJsonToDouble,
    )
    double? readerPadding,
    @JsonKey(name: "flutter_readerOrientation")
    ReaderOrientation? readerOrientation,
    @JsonKey(name: "flutter_readerTapInvert") TapInvert? readerTapInvert,
    @JsonKey(
      name: "webUI_shouldOffsetDoubleSpreads",
      fromJson: MangaMeta.fromJsonToBool,
    )
    bool? offsetDoublePages,
    @JsonKey(name: "flutter_scanlator") String? scanlator,
    @JsonKey(name: "flutter_chapterListMode") ChapterListMode? chapterListMode,
    @JsonKey(name: "flutter_rating", fromJson: MangaMeta.fromJsonToInt)
    int? rating,
    @JsonKey(name: "flutter_tags", fromJson: MangaMeta.fromJsonToStringList)
    List<String>? userTags,
    @JsonKey(
      name: "flutter_preferredScanlators",
      fromJson: MangaMeta.fromJsonToStringList,
    )
    List<String>? preferredScanlators,
    // This Kuchie-only sort flag is separate from webUI_sortBy/webUI_reverse.
    @JsonKey(
      name: "flutter_chapterSortIsAlphabetical",
      fromJson: MangaMeta.fromJsonToBool,
    )
    bool? chapterSortAlphabetical,
  }) = _MangaMeta;

  static bool? fromJsonToBool(dynamic val) => val != null && val is String
      ? val.toLowerCase().compareTo(true.toString()) == 0
      : null;

  static double? fromJsonToDouble(dynamic val) =>
      val != null && val is String ? double.parse(val) : null;

  static int? fromJsonToInt(dynamic val) =>
      val is String ? int.tryParse(val) : null;

  /// User tags are JSON arrays in string-valued meta; invalid values decode to null.
  static List<String>? fromJsonToStringList(dynamic val) {
    if (val is! String || val.isEmpty) return null;
    try {
      final decoded = jsonDecode(val);
      return decoded is List ? decoded.map((e) => e.toString()).toList() : null;
    } catch (_) {
      return null;
    }
  }

  factory MangaMeta.fromJson(Map<String, dynamic> json) =>
      _$MangaMetaFromJson(json);
}

extension MangaMetaPreferences on MangaMeta {
  List<String> get effectivePreferredScanlators {
    final stored = preferredScanlators;
    if (stored != null) return stored;
    final legacy = scanlator;
    // The legacy key's own name doubles as its "no filter" sentinel value.
    if (legacy == null || legacy == MangaMetaKeys.scanlator.key) {
      return const [];
    }
    return [legacy];
  }
}

extension MangaBaseExtensions on MangaBaseDto {
  /// The reader's title when they renamed the series.
  String get displayTitle => resolveDisplayTitle(
    title: title,
    meta: meta.map((m) => (key: m.key, value: m.value)),
  );

  String get displayCoverUrl => resolveDisplayCover(
    thumbnailUrl: thumbnailUrl,
    meta: meta.map((m) => (key: m.key, value: m.value)),
  );

  String? get coverVersion =>
      displayCoverUrl == thumbnailUrl ? thumbnailUrlLastFetched : null;
}

/// Title to show: the reader's when they renamed the series.
String resolveDisplayTitle({
  required String title,
  required Iterable<({String key, String value})> meta,
}) {
  for (final entry in meta) {
    if (entry.key == MangaEditKey.title.key && entry.value.trim().isNotEmpty) {
      return entry.value;
    }
  }
  return title;
}

/// Cover to draw: the custom link when set, else the server cover.
String resolveDisplayCover({
  required String? thumbnailUrl,
  required Iterable<({String key, String value})> meta,
}) {
  String? custom;
  for (final entry in meta) {
    if (entry.key == photoCoverMetaKey) {
      // A photo cover lives on the device that picked it; elsewhere the
      // link or the source's cover shows.
      if (DeviceCovers.instance.uriOf(entry.value) case final photo?) {
        return photo;
      }
    } else if (entry.key == MangaMetaKeys.customCover.key) {
      custom = entry.value.trim();
    }
  }
  if (custom != null && custom.isNotEmpty) return custom;
  return thumbnailUrl ?? '';
}

enum MangaMetaKeys {
  customCover("tsumiru_customCover"),
  invertTap("flutter_readerNavigationLayoutInvert"),
  readerNavigationLayout("flutter_readerNavigationLayout"),
  readerMode("flutter_readerMode"),
  readerPadding("flutter_readerPadding"),
  readerOrientation("flutter_readerOrientation"),
  readerTapInvert("flutter_readerTapInvert"),
  offsetDoublePages("webUI_shouldOffsetDoubleSpreads"),
  scanlator("flutter_scanlator"),
  chapterListMode("flutter_chapterListMode"),
  rating("flutter_rating"),
  tags("flutter_tags"),
  preferredScanlators("flutter_preferredScanlators"),
  // Keep this Kuchie-only flag separate from the WebUI sort keys.
  chapterSortAlphabetical("flutter_chapterSortIsAlphabetical");

  const MangaMetaKeys(this.key);
  final String key;
}
