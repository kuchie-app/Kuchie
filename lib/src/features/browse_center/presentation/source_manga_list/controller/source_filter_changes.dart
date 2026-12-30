// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

import '../../../domain/filter/filter_model.dart';

/// The choices in an open filter sheet or panel, by the filter's place in
/// [filters]: those of [applied] at first, and still with their filter when
/// the source lists more filters meanwhile.
ValueNotifier<Map<int, List<FilterChange>>> useSourceFilterChanges(
  List<Filter> filters,
  List<FilterChange> applied,
) {
  final changes = useState<Map<int, List<FilterChange>>>(const {});
  final listed = useRef(filters);
  // Before [applied], whose places are those of the new filters.
  useEffect(() {
    changes.value = _byPlace(
      moveFilterChanges(
        changes.value.values.flattenedToList,
        listed.value,
        filters,
      ),
    );
    listed.value = filters;
    return null;
  }, [filters]);
  useEffect(() {
    changes.value = _byPlace(applied);
    return null;
  }, [applied]);
  return changes;
}

Map<int, List<FilterChange>> _byPlace(List<FilterChange> changes) =>
    changes.groupListsBy((change) => change.position);

/// [changes] to the filters of [from], each at its filter's place in [to].
///
/// A change names its filter by place alone, and an extension that has read
/// its site lists genres before or among the filters it had. A change to a
/// filter that is gone, or now has other options, is dropped. Nothing can
/// have been picked in an empty list, so its changes are left as they are.
List<FilterChange> moveFilterChanges(
  List<FilterChange> changes,
  List<PrimitiveFilter> from,
  List<PrimitiveFilter> to,
) {
  if (from.isEmpty || listEquals(from, to)) return changes;
  final moved = <FilterChange>[];
  for (final change in changes) {
    final filter = from.elementAtOrNull(change.position);
    if (filter == null) continue;
    bool same(PrimitiveFilter? other) => filter is FilterGroup
        ? other is FilterGroup && other.name == filter.name
        : other == filter;
    final place = same(to.elementAtOrNull(change.position))
        ? change.position
        : to.indexWhere(same);
    if (place < 0) continue;
    final inGroup = change.groupChange;
    if (inGroup == null || filter is! FilterGroup) {
      moved.add(change.copyWith(position: place));
      continue;
    }
    for (final child in moveFilterChanges(
      [inGroup],
      filter.groupState,
      (to[place] as FilterGroup).groupState,
    )) {
      moved.add(change.copyWith(position: place, groupChange: child));
    }
  }
  return moved;
}
