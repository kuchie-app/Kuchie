// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';

import 'package:collection/collection.dart';

import '../../../../utils/misc/language_flag.dart';
import 'manga_edits.dart';
import 'manga_model.dart';

/// Which other sources' series a series is shown together with. Kept as
/// manga meta on each of them, beside the reader's edits, so it syncs, is
/// backed up and survives without any of the others. Combining changes
/// nothing else: every source keeps its own chapters and progress.
const sourceGroupMetaKey = 'kuchie_sources';

/// The meta Kuchie keeps per series beside its source's details.
final seriesOwnMetaKeys = {...MangaEditKey.keys, sourceGroupMetaKey};

/// One series' place in its group.
class SourceLink {
  const SourceLink({required this.group, required this.position, this.inAll});

  final String group;

  /// 0 is the source whose chapters, cover and title come first.
  final int position;

  /// Whether its chapters are mixed into "All sources"; null lets the
  /// language and the chapter numbers decide.
  final bool? inAll;

  static SourceLink? decode(String? value) {
    if (value == null || value.isEmpty) return null;
    try {
      return switch (jsonDecode(value)) {
        {'g': final String group, 'p': final int position} && final Map map
            when group.isNotEmpty =>
          SourceLink(
            group: group,
            position: position,
            inAll: switch (map['a']) {
              final bool inAll => inAll,
              _ => null,
            },
          ),
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }

  String encode() => jsonEncode({'g': group, 'p': position, 'a': ?inAll});

  @override
  bool operator ==(Object other) =>
      other is SourceLink &&
      other.group == group &&
      other.position == position &&
      other.inAll == inAll;

  @override
  int get hashCode => Object.hash(group, position, inAll);
}

class SourceMember {
  const SourceMember({
    required this.mangaId,
    required this.title,
    required this.sourceName,
    required this.language,
    required this.inAll,
  });

  final int mangaId;
  final String title;
  final String sourceName;

  /// The source's language, empty when it has none of its own.
  final String language;
  final bool? inAll;

  /// The name of its language for beside [sourceName], null for a source
  /// without its own or one whose name says it already.
  String? get languageName => switch (sourceLanguageName(language)) {
    final name? when !sourceName.contains(name) => name,
    _ => null,
  };

  @override
  bool operator ==(Object other) =>
      other is SourceMember &&
      other.mangaId == mangaId &&
      other.title == title &&
      other.sourceName == sourceName &&
      other.language == language &&
      other.inAll == inAll;

  @override
  int get hashCode => Object.hash(mangaId, title, sourceName, language, inAll);
}

/// Library series shown as one: at least two, the main one first.
class SourceGroup {
  const SourceGroup({required this.id, required this.members});

  final String id;
  final List<SourceMember> members;

  SourceMember get main => members.first;

  Iterable<int> get mangaIds => members.map((member) => member.mangaId);

  SourceMember? member(int mangaId) =>
      members.firstWhereOrNull((member) => member.mangaId == mangaId);

  @override
  bool operator ==(Object other) =>
      other is SourceGroup &&
      other.id == id &&
      const ListEquality<SourceMember>().equals(other.members, members);

  @override
  int get hashCode =>
      Object.hash(id, const ListEquality<SourceMember>().hash(members));
}

/// The link [manga]'s meta holds.
SourceLink? sourceLinkOf(MangaDto manga) {
  for (final meta in manga.meta) {
    if (meta.key == sourceGroupMetaKey) return SourceLink.decode(meta.value);
  }
  return null;
}

/// The name of a source's language, null for one without its own.
String? sourceLanguageName(String language) =>
    namesLanguage(language) ? languageDisplayName(language) : null;

/// What to call each of [series] beside the others: its source's name, with
/// the language when one source gives several. Two series of one source also
/// name the series; one whose source is gone has only its title.
List<String> sourceNamesOf(List<MangaDto> series) {
  String name(MangaDto manga) => manga.source?.name ?? manga.title;
  String full(MangaDto manga) =>
      [name(manga), ?sourceLanguageName(manga.source?.lang ?? '')].join(' · ');
  bool alone(MangaDto manga, String Function(MangaDto) label) =>
      series.where((other) => label(other) == label(manga)).length < 2;
  return [
    for (final manga in series)
      if (alone(manga, name))
        name(manga)
      else if (alone(manga, full))
        full(manga)
      else
        {name(manga), manga.title}.join(' · '),
  ];
}

/// The groups of [library], by each member's number. A series whose partners
/// are gone stands on its own again, so a broken link never hides one.
/// [changes] are links not saved yet; null takes one away.
Map<int, SourceGroup> sourceGroupsOf(
  Iterable<MangaDto> library, {
  Map<int, SourceLink?> changes = const {},
}) {
  final linked = <String, List<(SourceLink, MangaDto)>>{};
  for (final manga in library) {
    final link = changes.containsKey(manga.id)
        ? changes[manga.id]
        : sourceLinkOf(manga);
    if (link != null) (linked[link.group] ??= []).add((link, manga));
  }
  if (linked.isEmpty) return const {};
  final groups = <int, SourceGroup>{};
  for (final MapEntry(key: id, value: entries) in linked.entries) {
    if (entries.length < 2) continue;
    entries.sort((a, b) {
      final byPosition = a.$1.position.compareTo(b.$1.position);
      return byPosition != 0 ? byPosition : a.$2.id.compareTo(b.$2.id);
    });
    final names = sourceNamesOf([for (final (_, manga) in entries) manga]);
    final group = SourceGroup(
      id: id,
      members: [
        for (final (index, (link, manga)) in entries.indexed)
          SourceMember(
            mangaId: manga.id,
            title: manga.title,
            sourceName: names[index],
            language: manga.source?.lang ?? '',
            inAll: link.inAll,
          ),
      ],
    );
    for (final member in group.members) {
      groups[member.mangaId] = group;
    }
  }
  return groups;
}

/// Languages that name no language: the source offers several, or none.
const _anyLanguage = {'', 'all', 'other', 'localsourcelang', 'multi'};

/// Whether two sources can fill each other's gaps without a chapter suddenly
/// being in another language.
bool sameSourceLanguage(String a, String b) =>
    _baseLanguage(a) == _baseLanguage(b) ||
    !namesLanguage(a) ||
    !namesLanguage(b);

/// Whether a source's [language] is one in particular.
bool namesLanguage(String language) =>
    !_anyLanguage.contains(_baseLanguage(language));

String _baseLanguage(String language) =>
    language.trim().toLowerCase().split(RegExp('[-_]')).first;
