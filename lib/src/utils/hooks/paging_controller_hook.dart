// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';

typedef ServerPage<ItemType> = ({List<ItemType> items, bool hasNextPage});

/// Uses server hasNextPage flags; epoch checks discard flags from requests predating a refresh.
class ServerPagingController<ItemType> extends PagingController<int, ItemType> {
  factory ServerPagingController({
    required int firstPageKey,
    required Future<ServerPage<ItemType>> Function(int pageKey) fetchPage,
  }) => ServerPagingController._(
    _PageFlag(),
    firstPageKey: firstPageKey,
    fetchPage: fetchPage,
  );

  ServerPagingController._(
    this._flag, {
    required int firstPageKey,
    required Future<ServerPage<ItemType>> Function(int pageKey) fetchPage,
  }) : super(
         getNextPageKey: (state) {
           final lastKey = state.keys?.lastOrNull;
           if (lastKey == null) return firstPageKey;
           return _flag.hasNextPage ? lastKey + 1 : null;
         },
         fetchPage: (pageKey) async {
           final epoch = _flag.epoch;
           final page = await fetchPage(pageKey);
           if (epoch == _flag.epoch) _flag.hasNextPage = page.hasNextPage;
           return page.items;
         },
       );

  final _PageFlag _flag;

  /// Puts [items] in as the first page and drops the pages after it, as a
  /// fresh answer replacing a saved first page: the list never goes empty
  /// in between. A request still out is dropped.
  void replaceFirstPage(List<ItemType> items, {required bool hasNextPage}) {
    final key = value.keys?.firstOrNull;
    if (key == null) return;
    cancel();
    _flag
      ..epoch += 1
      ..hasNextPage = hasNextPage;
    value = value.copyWith(
      pages: [items],
      keys: [key],
      hasNextPage: hasNextPage,
      isLoading: false,
      error: null,
    );
  }

  /// Starts over and asks for the first page at once. The list asks for it
  /// only after its next frame, which never comes while the screen sits
  /// behind another tab or nothing else changes; it then showed the loading
  /// face for good (Updates on a fresh install).
  @override
  void refresh() {
    _flag
      ..epoch += 1
      ..hasNextPage = true;
    super.refresh();
    fetchNextPage();
  }
}

class _PageFlag {
  int epoch = 0;
  bool hasNextPage = true;
}

/// Disposed automatically; fetchPage is captured once, so read changing values through a ref.
ServerPagingController<ItemType> useServerPagingController<ItemType>({
  required int firstPageKey,
  required Future<ServerPage<ItemType>> Function(int pageKey) fetchPage,
}) {
  final controller = useMemoized(
    () => ServerPagingController<ItemType>(
      firstPageKey: firstPageKey,
      fetchPage: fetchPage,
    ),
  );
  useEffect(() => controller.dispose, [controller]);
  return controller;
}
