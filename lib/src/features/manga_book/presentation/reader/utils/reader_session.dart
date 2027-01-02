// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'reader_progress.dart';

/// What stays as it is when the reading mode changes in an open reader. The
/// paged and the long strip modes are widgets of their own: one goes and the
/// other starts where it was.
class ReaderSession {
  ReaderSession(this.context, this.ref);

  /// The reader's own, for panels that stay open over the change.
  final BuildContext context;
  final WidgetRef ref;

  /// The current mode's.
  ReaderProgress? progress;

  /// Whether the bars show. Null until the first mode is up.
  ValueNotifier<bool>? barsVisible;

  /// Chapters whose page on another device was already offered.
  final offeredElsewhere = <int>{};

  /// The chapter and page the first mode showed first.
  (int, int)? openedAt;

  /// Pushes (or pulls) the page on screen to KOReader's sync server.
  ValueChanged<bool>? syncKoReader;

  static ReaderSession? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ReaderSessionScope>()?.session;
}

class ReaderSessionScope extends InheritedWidget {
  const ReaderSessionScope({
    super.key,
    required this.session,
    required super.child,
  });

  final ReaderSession session;

  @override
  bool updateShouldNotify(ReaderSessionScope oldWidget) =>
      session != oldWidget.session;
}
