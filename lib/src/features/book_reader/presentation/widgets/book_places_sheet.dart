// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../widgets/app_bottom_sheet.dart';
import '../../../local_collection/data/files/local_document.dart';
import '../../../local_collection/presentation/local_ui.dart';
import '../../../settings/presentation/reader/widgets/reader_setting_tiles.dart';
import '../../domain/book_spot.dart';

enum BookPlaces { contents, bookmarks }

/// The contents of a book and the places marked in it. [onOpen] gets where a
/// picked one is.
Future<void> showBookPlaces(
  BuildContext context, {
  required BookPlaces first,
  required List<BookChapter> contents,
  required String? current,
  required ValueListenable<List<BookBookmark>> bookmarks,
  required ValueChanged<String> onOpen,
  required ValueChanged<BookBookmark> onRemove,
}) => showAppBottomSheet<void>(
  context: context,
  builder: (_) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: .6,
    minChildSize: .3,
    maxChildSize: .92,
    builder: (_, scroll) => _BookPlacesSheet(
      scroll: scroll,
      first: first,
      contents: contents,
      current: current,
      bookmarks: bookmarks,
      onOpen: onOpen,
      onRemove: onRemove,
    ),
  ),
);

class _BookPlacesSheet extends StatefulWidget {
  const _BookPlacesSheet({
    required this.scroll,
    required this.first,
    required this.contents,
    required this.current,
    required this.bookmarks,
    required this.onOpen,
    required this.onRemove,
  });

  final ScrollController scroll;
  final BookPlaces first;
  final List<BookChapter> contents;
  final String? current;
  final ValueListenable<List<BookBookmark>> bookmarks;
  final ValueChanged<String> onOpen;
  final ValueChanged<BookBookmark> onRemove;

  @override
  State<_BookPlacesSheet> createState() => _BookPlacesSheetState();
}

class _BookPlacesSheetState extends State<_BookPlacesSheet> {
  static const _rowHeight = 48.0;
  late BookPlaces _shown = widget.first;

  /// Where the reader is in the contents.
  late final int _current = widget.current == null
      ? -1
      : widget.contents.lastIndexWhere((c) => c.href == widget.current);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _shown != BookPlaces.contents || _current < 4) return;
      if (!widget.scroll.hasClients) return;
      final position = widget.scroll.position;
      position.jumpTo(
        ((_current - 2) * _rowHeight).clamp(0, position.maxScrollExtent),
      );
    });
  }

  void _open(String place) {
    Navigator.pop(context);
    widget.onOpen(place);
  }

  Widget _empty(String text) => ListView(
    controller: widget.scroll,
    padding: const EdgeInsets.all(32),
    children: [
      Text(
        text,
        textAlign: TextAlign.center,
        style: context.textTheme.bodyMedium?.copyWith(
          color: context.theme.colorScheme.onSurfaceVariant,
        ),
      ),
    ],
  );

  Widget _contents() {
    if (widget.contents.isEmpty) {
      return _empty(
        localText(
          context,
          'This book has no table of contents.',
          'Buku ini tidak punya daftar isi.',
        ),
      );
    }
    final colors = context.theme.colorScheme;
    return ListView.builder(
      controller: widget.scroll,
      itemExtent: _rowHeight,
      itemCount: widget.contents.length,
      itemBuilder: (context, i) {
        final (:label, :href, :depth) = widget.contents[i];
        final here = i == _current;
        return ListTile(
          dense: true,
          selected: here,
          contentPadding: EdgeInsetsDirectional.only(
            start: 20 + 16.0 * depth.clamp(0, 5),
            end: 20,
          ),
          title: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.textTheme.bodyLarge?.copyWith(
              color: here ? colors.primary : colors.onSurface,
              fontWeight: here ? FontWeight.w600 : null,
            ),
          ),
          onTap: href == null ? null : () => _open(href),
        );
      },
    );
  }

  Widget _bookmarks() => ValueListenableBuilder(
    valueListenable: widget.bookmarks,
    builder: (context, bookmarks, _) {
      if (bookmarks.isEmpty) {
        return _empty(
          localText(context, 'No bookmarks yet.', 'Belum ada penanda.'),
        );
      }
      return ListView.builder(
        controller: widget.scroll,
        itemCount: bookmarks.length,
        itemBuilder: (context, i) {
          final bookmark = bookmarks[i];
          final percent = '${bookmark.percent}%';
          return ListTile(
            contentPadding: const EdgeInsetsDirectional.only(start: 20, end: 8),
            title: Text(
              bookmark.label.isEmpty ? percent : bookmark.label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: bookmark.label.isEmpty ? null : Text(percent),
            trailing: IconButton(
              tooltip: context.l10n.removeBookmark,
              icon: const Icon(FluentIcons.delete_24_regular),
              onPressed: () => widget.onRemove(bookmark),
            ),
            onTap: () => _open(bookmark.place),
          );
        },
      );
    },
  );

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ReaderSettingSegments<BookPlaces>(
        values: BookPlaces.values,
        selected: _shown,
        labelOf: (value) => switch (value) {
          BookPlaces.contents => localText(context, 'Contents', 'Daftar isi'),
          BookPlaces.bookmarks => localText(context, 'Bookmarks', 'Penanda'),
        },
        onSelected: (value) => setState(() => _shown = value),
      ),
      Expanded(
        child: switch (_shown) {
          BookPlaces.contents => _contents(),
          BookPlaces.bookmarks => _bookmarks(),
        },
      ),
    ],
  );
}
