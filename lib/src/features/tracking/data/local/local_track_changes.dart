import 'dart:async';

import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';

/// A series whose Local track records changed, with the records now.
typedef LocalTrackChange = ({
  int mangaId,
  List<Fragment$MangaDto$trackRecords$nodes> records,
});

/// Told of every Local track record change, so the series page shows it
/// without the tracking data reaching into the page's own state.
final localTrackChangesProvider = Provider<StreamController<LocalTrackChange>>((
  ref,
) {
  final changes = StreamController<LocalTrackChange>.broadcast(sync: true);
  ref.onDispose(changes.close);
  return changes;
});
