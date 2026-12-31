// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:material_ui/material_ui.dart';

import '../../../../constants/app_sizes.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../widgets/app_bottom_sheet.dart';
import '../../../../widgets/search_field.dart';
import '../../../local_collection/presentation/local_ui.dart';
import '../book_search.dart';

/// Searches the open book. [onSearch] gets what is typed, [onOpen] the place
/// of a picked match.
Future<void> showBookSearch(
  BuildContext context, {
  required BookSearch search,
  required ValueChanged<String> onSearch,
  required ValueChanged<String> onOpen,
}) => showAppBottomSheet<void>(
  context: context,
  builder: (sheet) => FractionallySizedBox(
    heightFactor: .85,
    child: _BookSearchSheet(search: search, onSearch: onSearch, onOpen: onOpen),
  ),
);

class _BookSearchSheet extends StatelessWidget {
  const _BookSearchSheet({
    required this.search,
    required this.onSearch,
    required this.onOpen,
  });

  final BookSearch search;
  final ValueChanged<String> onSearch;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colorScheme;
    return Column(
      children: [
        Padding(
          padding: KEdgeInsets.h16v4.size,
          child: SearchField(
            initialText: search.query,
            autofocus: search.query.isEmpty,
            hintText: localText(
              context,
              'Search this book',
              'Cari di buku ini',
            ),
            onChanged: (text) => onSearch(text ?? ''),
            onSubmitted: (text) => onSearch(text ?? ''),
          ),
        ),
        Expanded(
          child: ListenableBuilder(
            listenable: search,
            builder: (context, _) {
              final results = search.results;
              if (results.isEmpty) {
                return Center(
                  child: search.running
                      ? const CircularProgressIndicator()
                      : search.query.isEmpty
                      ? null
                      : Text(
                          localText(
                            context,
                            'Nothing found.',
                            'Tidak ditemukan.',
                          ),
                          style: context.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                );
              }
              return ListView.builder(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                itemCount: results.length,
                itemBuilder: (context, i) {
                  final result = results[i];
                  final first =
                      result.chapter.isNotEmpty &&
                      (i == 0 || results[i - 1].chapter != result.chapter);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (first)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                          child: Text(
                            result.chapter,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.textTheme.titleSmall,
                          ),
                        ),
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 20,
                        ),
                        title: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(text: result.before),
                              TextSpan(
                                text: result.match,
                                style: TextStyle(
                                  color: colors.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              TextSpan(text: result.after),
                            ],
                          ),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: context.textTheme.bodyMedium,
                        ),
                        onTap: () {
                          Navigator.pop(context);
                          onOpen(result.place);
                        },
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
