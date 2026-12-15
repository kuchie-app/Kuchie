// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../routes/router_config.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../widgets/emoticons.dart';
import '../../../../local_collection/data/local_manga_book_repository.dart';
import '../../../../sync/controller/server_mode.dart';

/// A series page without chapters: refresh, get the extension it needs, or
/// wait for the server that lists them.
class NoChaptersFound extends ConsumerWidget {
  const NoChaptersFound({
    super.key,
    required this.mangaId,
    required this.onRefresh,
  });

  final int mangaId;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final needsServer =
        ref.watch(chaptersNeedServerProvider(mangaId)).value ?? false;
    final missing = needsServer
        ? null
        : ref.watch(missingExtensionProvider(mangaId)).value;
    final kept = missing == null
        ? 0
        : ref.watch(keptReadsProvider(mangaId)).value ?? 0;
    return Emoticons(
      title: context.l10n.noChaptersFound,
      subTitle: needsServer
          ? context.l10n.needsServerConnection
          : missing == null
          ? null
          : kept > 0
          ? context.l10n.noChaptersMissingExtensionKept(missing, kept)
          : context.l10n.noChaptersMissingExtension(missing),
      button: missing == null
          ? TextButton(
              onPressed: () {
                // The server may be back: its screens then list the chapters.
                if (needsServer) {
                  unawaited(ref.read(serverAwayWatcherProvider).check());
                }
                onRefresh();
              },
              child: Text(context.l10n.refresh),
            )
          : TextButton(
              onPressed: () => const BrowseExtensionRoute().go(context),
              child: Text(context.l10n.extensions),
            ),
    );
  }
}
