// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../widgets/lifted_reorder_proxy.dart';
import '../../../../local_collection/presentation/local_ui.dart';
import '../../../domain/source/source_model.dart';
import '../controller/source_controller.dart';
import 'source_list_tile.dart';

/// Right after the Pinned heading in Sources: turns the rows under it into
/// [PinnedSourcesOrder].
class ReorderPinnedButton extends StatelessWidget {
  const ReorderPinnedButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onPressed,
    tooltip: localText(context, 'Reorder', 'Ubah urutan'),
    iconSize: 20,
    icon: const Icon(FluentIcons.arrow_sort_24_regular),
  );
}

/// At the end of that heading while the rows are dragged: turns them back.
class ReorderDoneButton extends StatelessWidget {
  const ReorderDoneButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    child: Text(localText(context, 'Done', 'Selesai')),
  );
}

/// The pinned sources in their place on the page, each with a handle to drag
/// it. Every move counts at once.
class PinnedSourcesOrder extends ConsumerWidget {
  const PinnedSourcesOrder({super.key, required this.sources});

  final List<SourceDto> sources;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SliverReorderableList(
    itemCount: sources.length,
    proxyDecorator: liftedReorderProxy(
      color: context.theme.colorScheme.surfaceContainerHigh,
    ),
    onReorderItem: (from, to) {
      final ids = [for (final source in sources) source.id];
      ids.insert(to, ids.removeAt(from));
      ref.read(sourcePinnedOrderProvider.notifier).arrange(ids);
    },
    itemBuilder: (context, index) => SourceListTile(
      key: ValueKey(sources[index].id),
      source: sources[index],
      handle: ReorderableDragStartListener(
        index: index,
        child: Semantics(
          label: localText(context, 'Move', 'Pindahkan'),
          child: const SizedBox.square(
            dimension: 48,
            child: Icon(FluentIcons.re_order_24_regular),
          ),
        ),
      ),
    ),
  );
}
