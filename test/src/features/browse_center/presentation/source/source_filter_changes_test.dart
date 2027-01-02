// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/browse_center/domain/filter/filter_model.dart';
import 'package:kuchie/src/features/browse_center/presentation/source_manga_list/controller/source_filter_changes.dart';
import 'package:kuchie/src/features/browse_center/presentation/source_manga_list/controller/source_manga_controller.dart';

Map<String, Object?> _checkBox(String name) => {
  '__typename': 'CheckBoxFilter',
  'name': name,
  'checkBoxState': false,
};

Map<String, Object?> _select(String name, List<String> options) => {
  '__typename': 'SelectFilter',
  'name': name,
  'selectState': 0,
  'displayValues': options,
};

Map<String, Object?> _group(String name, List<String> children) => {
  '__typename': 'GroupFilter',
  'name': name,
  'groupState': [for (final child in children) _checkBox(child)],
};

List<Filter> _filters(List<Map<String, Object?>> filters) => [
  for (final filter in filters) Filter.fromJson(filter),
];

FilterChange _tick(int position) =>
    FilterChange(checkBoxState: true, position: position);

FilterChange _inGroup(int position, int child) =>
    FilterChange(position: position, groupChange: _tick(child));

void main() {
  test('a change goes where its filter went', () {
    expect(
      moveFilterChanges(
        [_tick(1), FilterChange(selectState: 1, position: 0)],
        _filters([
          _select('Sort', ['New', 'Popular']),
          _checkBox('Completed'),
        ]),
        _filters([
          _group('Genres', ['Action']),
          _select('Sort', ['New', 'Popular']),
          _checkBox('Completed'),
        ]),
      ),
      [_tick(2), FilterChange(selectState: 1, position: 1)],
    );
  });

  test('a group that gains choices keeps those picked', () {
    expect(
      moveFilterChanges(
        [_inGroup(0, 0), _inGroup(0, 1)],
        _filters([
          _group('Genres', ['Action', 'Drama']),
        ]),
        _filters([
          _checkBox('Completed'),
          _group('Genres', ['Action', 'Comedy', 'Drama']),
        ]),
      ),
      [_inGroup(1, 0), _inGroup(1, 2)],
    );
  });

  test('a change without its filter is dropped', () {
    final before = _filters([
      _checkBox('Hot'),
      _select('Genre', ['All', 'Action']),
      _group('Tags', ['Isekai']),
    ]);
    expect(
      moveFilterChanges(
        [
          _tick(0),
          FilterChange(selectState: 1, position: 1),
          _inGroup(2, 0),
          _tick(9),
        ],
        before,
        _filters([
          _select('Genre', ['All', 'Comedy', 'Action']),
          _group('Tags', ['School']),
        ]),
      ),
      isEmpty,
    );
  });

  test('of two equal filters, the one in the same place is meant', () {
    final twins = [_checkBox('Any'), _checkBox('Any')];
    expect(
      moveFilterChanges(
        [_tick(1)],
        _filters(twins),
        _filters([...twins, _checkBox('New')]),
      ),
      [_tick(1)],
    );
  });

  test('applied filters stay with their filter from one visit to the next', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final provider = appliedSourceFilterProvider('1');
    final applied = container.read(provider.notifier)
      ..follow(_filters([_checkBox('Completed')]))
      ..apply([_tick(0)])
      ..follow(_filters([_checkBox('Completed')]));
    expect(container.read(provider), [_tick(0)]);

    applied.follow(_filters([_checkBox('Romance'), _checkBox('Completed')]));
    expect(container.read(provider), [_tick(1)]);
  });
}
