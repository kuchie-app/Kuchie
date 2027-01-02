// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';

import '../../../../graphql/__generated__/schema.graphql.dart';

/// What the reader changed on a library series, kept as manga meta beside
/// the source's details, so a refresh never overwrites it. Each field falls
/// back to the source on its own.
enum MangaEditKey {
  title('kuchie_title'),
  altTitles('kuchie_altTitles'),
  author('kuchie_author'),
  artist('kuchie_artist'),
  description('kuchie_description'),
  status('kuchie_status'),

  /// Source genres the reader took off the tag list.
  hiddenGenres('kuchie_hiddenGenres');

  const MangaEditKey(this.key);
  final String key;

  static final keys = {for (final edit in values) edit.key};
}

/// Tags the reader added; source genres stay in the source's own list.
const userTagsMetaKey = 'flutter_tags';

/// Which way an imported comic says its pages turn: 'true' when right to
/// left. Kept with the edits, which every list of the library carries.
const rightToLeftMetaKey = 'kuchie_rightToLeft';

/// Marks a series of imported PDFs, books or documents. Never stored.
const documentMetaKey = 'kuchie_document';

/// A cover picked from Photos or Files: a file name kept on this device only.
const photoCoverMetaKey = 'kuchie_photoCover';

class MangaEdits {
  const MangaEdits({
    this.title,
    this.altTitles,
    this.author,
    this.artist,
    this.description,
    this.status,
    this.hiddenGenres = const [],
  });

  factory MangaEdits.fromMeta(Map<String, String> meta) => MangaEdits(
    title: _text(meta[MangaEditKey.title.key]),
    altTitles: decodeTagList(meta[MangaEditKey.altTitles.key]),
    author: meta[MangaEditKey.author.key],
    artist: meta[MangaEditKey.artist.key],
    description: meta[MangaEditKey.description.key],
    status: switch (meta[MangaEditKey.status.key]) {
      final String name => _status(name),
      null => null,
    },
    hiddenGenres:
        decodeTagList(meta[MangaEditKey.hiddenGenres.key]) ?? const [],
  );

  /// Null keeps the source's title; an empty title is never saved.
  final String? title;

  /// The reader's own; sources don't list alternative titles.
  final List<String>? altTitles;

  /// Null keeps the source's value; an empty string clears it on purpose.
  final String? author;
  final String? artist;
  final String? description;
  final Enum$MangaStatus? status;
  final List<String> hiddenGenres;

  bool get isEmpty =>
      title == null &&
      altTitles == null &&
      author == null &&
      artist == null &&
      description == null &&
      status == null &&
      hiddenGenres.isEmpty;

  /// The meta to write: null deletes the key.
  Map<String, String?> toMeta() => {
    MangaEditKey.title.key: title,
    MangaEditKey.altTitles.key: altTitles == null || altTitles!.isEmpty
        ? null
        : jsonEncode(altTitles),
    MangaEditKey.author.key: author,
    MangaEditKey.artist.key: artist,
    MangaEditKey.description.key: description,
    MangaEditKey.status.key: status?.name,
    MangaEditKey.hiddenGenres.key: hiddenGenres.isEmpty
        ? null
        : jsonEncode(hiddenGenres),
  };

  static String? _text(String? value) =>
      value == null || value.trim().isEmpty ? null : value;

  static Enum$MangaStatus? _status(String name) {
    for (final status in Enum$MangaStatus.values) {
      if (status != Enum$MangaStatus.$unknown && status.name == name) {
        return status;
      }
    }
    return null;
  }
}

/// A JSON string array as meta keeps it; null when absent or unreadable.
List<String>? decodeTagList(String? encoded) {
  if (encoded == null || encoded.isEmpty) return null;
  try {
    final decoded = jsonDecode(encoded);
    return decoded is List
        ? [
            for (final item in decoded)
              if (item is String && item.trim().isNotEmpty) item,
          ]
        : null;
  } on FormatException {
    return null;
  }
}

/// The one tag list a series shows: its source genres without the ones the
/// reader took off, then the reader's own tags. Case-insensitive, no blanks,
/// first spelling kept.
List<String> mergedTags({
  required Iterable<String> genres,
  required Iterable<String> userTags,
  Iterable<String> hidden = const [],
}) {
  final hiddenKeys = {for (final tag in hidden) tag.trim().toLowerCase()};
  final seen = <String>{};
  return [
    for (final tag in [...genres, ...userTags])
      if (tag.trim() case final trimmed
          when trimmed.isNotEmpty &&
              !hiddenKeys.contains(trimmed.toLowerCase()) &&
              seen.add(trimmed.toLowerCase()))
        trimmed,
  ];
}

/// How a tag list the reader saved splits again: source genres missing from
/// it become hidden, tags the source lacks become the reader's own.
({List<String> userTags, List<String> hiddenGenres}) splitTags({
  required Iterable<String> genres,
  required Iterable<String> tags,
}) {
  final cleaned = mergedTags(genres: const [], userTags: tags);
  final kept = {for (final tag in cleaned) tag.toLowerCase()};
  final sourceKeys = <String>{};
  final hidden = <String>[];
  for (final genre in genres) {
    final key = genre.trim().toLowerCase();
    if (key.isEmpty || !sourceKeys.add(key)) continue;
    if (!kept.contains(key)) hidden.add(genre.trim());
  }
  return (
    userTags: [
      for (final tag in cleaned)
        if (!sourceKeys.contains(tag.toLowerCase())) tag,
    ],
    hiddenGenres: hidden,
  );
}
