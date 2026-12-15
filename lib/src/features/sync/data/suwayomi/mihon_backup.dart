import 'dart:typed_data';

import '../../../settings/data/backup/mihon_backup_codec.dart';

// A minimal Mihon backup that Suwayomi's `restoreBackup` reads, to create
// manga in the server library; `tool/qa/sync_spike/backup.py` is the
// reference spike S3 used.

/// A manga to create in the server library.
class BackupSeries {
  const BackupSeries({
    required this.sourceId,
    required this.url,
    required this.title,
    this.sourceName = '',
    this.addedAt,
  });

  /// The Mihon source id, a signed 64-bit number as text.
  final String sourceId;
  final String url;
  final String title;
  final String sourceName;
  final DateTime? addedAt;
}

/// The backup bytes for [series], each a library favourite.
Uint8List encodeMihonBackup(List<BackupSeries> series) {
  final sources = <int, String>{};
  final manga = [
    for (final entry in series)
      MihonManga(
        source: int.parse(entry.sourceId),
        url: entry.url,
        title: entry.title,
        dateAdded: entry.addedAt?.millisecondsSinceEpoch ?? 0,
      ),
  ];
  for (final entry in series) {
    sources.putIfAbsent(int.parse(entry.sourceId), () => entry.sourceName);
  }
  return encodeMihonBackupFile(
    MihonBackup(
      manga: manga,
      sources: [
        for (final MapEntry(key: id, value: name) in sources.entries)
          MihonSource(sourceId: id, name: name),
      ],
    ),
  );
}
