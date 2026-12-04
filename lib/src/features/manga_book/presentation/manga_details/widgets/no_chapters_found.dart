// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../routes/router_config.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../widgets/emoticons.dart';
import '../../../../local_collection/data/local_manga_book_repository.dart';

/// A series page without chapters: refresh, or get the extension it needs.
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
    final missing = ref.watch(missingExtensionProvider(mangaId)).value;
    return Emoticons(
      title: context.l10n.noChaptersFound,
      subTitle: missing == null
          ? null
          : context.l10n.noChaptersMissingExtension(missing),
      button: missing == null
          ? TextButton(onPressed: onRefresh, child: Text(context.l10n.refresh))
          : TextButton(
              onPressed: () => const BrowseExtensionRoute().go(context),
              child: Text(context.l10n.extensions),
            ),
    );
  }
}
