// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../constants/app_sizes.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/misc/readable_error.dart';
import '../../../../../utils/misc/toast/toast.dart';
import '../../../../../widgets/popup_widgets/app_dialog.dart';
import '../../../../local_collection/data/local_collection_providers.dart';
import '../../../../local_collection/data/local_library_bridge.dart';
import '../../../../manga_book/data/manga_book/manga_book_repository.dart';
import '../../../../manga_book/domain/manga/manga_model.dart';
import '../../../data/default_category.dart';
import '../../category/controller/edit_category_controller.dart';
import '../controller/library_manga_list.dart';

/// Mixed categories stay unchanged unless tapped; a tap adds all unless already all-in.

/// Pops true once saved, so the caller keeps its selection on Cancel.
class EditMangasCategoryDialog extends HookConsumerWidget {
  const EditMangasCategoryDialog({super.key, required this.mangas});
  final List<MangaDto> mangas;

  /// Goes on after the dialog has closed.
  Future<void> _save(
    ProviderContainer container, {
    required List<int> addTo,
    required List<int> removeFrom,
  }) async {
    final toast = container.read(toastProvider);
    final ids = [for (final m in mangas) m.id];
    try {
      if (container.read(localLibraryActiveProvider)) {
        // Local mode: this iPhone's catalog.
        await updateLocalSeriesCategories(
          await container.read(localCollectionServicesProvider.future),
          await container.read(localLibraryIndexProvider.future),
          ids,
          addTo: addTo,
          removeFrom: removeFrom,
        );
        container.read(localLibraryActionsProvider).changed?.call();
        container.invalidate(localLibraryIndexProvider);
      } else {
        await container
            .read(mangaBookRepositoryProvider)
            .updateMangasCategories(ids, addTo: addTo, removeFrom: removeFrom);
      }
    } catch (e) {
      toast?.showServerError(e);
      return;
    }
    container.invalidate(libraryMangaListProvider);
    container.invalidate(categoryControllerProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final defaultId = ref.watch(settledDefaultCategoryIdProvider);
    final known = ref.watch(categoryControllerProvider);
    final categories = (known.value ?? const [])
        .where((c) => defaultId != null && c.id != defaultId)
        .toList();

    final memberIds = [
      for (final m in mangas) {for (final n in m.categories.nodes) n.id},
    ];
    final initial = useMemoized<Map<int, bool?>>(
      () => {
        for (final c in categories) c.id: categoryMembership(memberIds, c.id),
      },
      [categories.map((c) => c.id).join(','), mangas.length],
    );
    // Seed synchronously for the first frame; the effect handles later category changes.
    final current = useState<Map<int, bool?>>({...initial});
    useEffect(() {
      current.value = {...initial};
      return null;
    }, [initial]);

    void apply() {
      final addTo = <int>[];
      final removeFrom = <int>[];
      for (final c in categories) {
        final now = current.value[c.id];
        if (now == initial[c.id]) continue; // untouched → leave as-is
        if (now == true) {
          addTo.add(c.id);
        } else if (now == false) {
          removeFrom.add(c.id);
        }
      }
      if (addTo.isNotEmpty || removeFrom.isNotEmpty) {
        unawaited(
          _save(
            ProviderScope.containerOf(context, listen: false),
            addTo: addTo,
            removeFrom: removeFrom,
          ),
        );
      }
      Navigator.pop(context, true);
    }

    return AdaptiveAppAlert(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.l10n.editCategory),
          Text(
            context.l10n.migrationSeriesCount(mangas.length),
            style: context.textTheme.bodySmall,
          ),
        ],
      ),
      contentPadding: KEdgeInsets.h8v16.size,
      content: categories.isEmpty
          ? Padding(
              padding: KEdgeInsets.h16.size,
              child: known.isLoading && !known.hasValue
                  ? const Center(
                      heightFactor: 1,
                      child: CircularProgressIndicator(),
                    )
                  : Text(
                      known.hasValue
                          ? context.l10n.noCategoriesFoundAlt
                          : readableError(context, known.error),
                    ),
            )
          : ConstrainedBox(
              constraints: BoxConstraints(maxHeight: context.height * .6),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final c in categories)
                      CheckboxListTile(
                        tristate: true,
                        value: current.value[c.id],
                        title: Text(c.name),
                        onChanged: (_) {
                          current.value = {
                            ...current.value,
                            c.id: current.value[c.id] == true ? false : true,
                          };
                        },
                      ),
                  ],
                ),
              ),
            ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.l10n.cancel),
        ),
        TextButton(
          onPressed: categories.isEmpty ? null : apply,
          child: Text(context.l10n.save),
        ),
      ],
    );
  }
}

/// true means all selected series, false none, and null mixed membership.
bool? categoryMembership(List<Set<int>> perMangaCategoryIds, int categoryId) {
  if (perMangaCategoryIds.isEmpty) return false;
  final inCount = perMangaCategoryIds
      .where((ids) => ids.contains(categoryId))
      .length;
  if (inCount == 0) return false;
  if (inCount == perMangaCategoryIds.length) return true;
  return null;
}
