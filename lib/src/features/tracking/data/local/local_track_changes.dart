import 'dart:async';

import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';

/// A series whose track records (kept by Kuchie) changed, with the records
/// now. [library] when what the Library reads (bound trackers, status,
/// score) changed.
typedef LocalTrackChange = ({
  int mangaId,
  List<Fragment$MangaDto$trackRecords$nodes> records,
  bool library,
});

/// Told of every change of Kuchie's track records, in both modes, so the
/// series page and the Library show it without the tracking data reaching
/// into their state.
final localTrackChangesProvider = Provider<StreamController<LocalTrackChange>>((
  ref,
) {
  final changes = StreamController<LocalTrackChange>.broadcast(sync: true);
  ref.onDispose(changes.close);
  return changes;
});
