import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../utils/extensions/custom_extensions.dart';
import '../../../widgets/app_bottom_sheet.dart';
import '../../../widgets/emoticons.dart';
import '../../../widgets/shell/detail_navigation_shell_screen.dart';
import '../../local_collection/presentation/local_ui.dart';
import '../data/app_storage.dart';

/// Something that can be removed to free space.
class StorageEntry {
  const StorageEntry({
    required this.id,
    required this.title,
    required this.bytes,
    required this.remove,
    this.details = const [],
    this.date,
    this.cover,
    this.onOpen,
  });

  final String id;
  final String title;
  final int bytes;

  /// Short facts after the size, such as its chapters and extension.
  final List<String> details;
  final DateTime? date;
  final Widget? cover;

  /// Shows it, to check before removing.
  final VoidCallback? onOpen;
  final Future<void> Function() remove;
}

enum _Order { largest, oldest, newest, name }

/// Entries to pick and remove, largest first. The button says how much space
/// the choice frees.
class ManageStorageScreen extends StatefulWidget {
  const ManageStorageScreen({
    super.key,
    required this.title,
    required this.load,
    required this.warning,
  });

  final String title;
  final Future<List<StorageEntry>> Function() load;

  /// What removing means, shown before it happens.
  final String warning;

  @override
  State<ManageStorageScreen> createState() => _ManageStorageScreenState();
}

class _ManageStorageScreenState extends State<ManageStorageScreen> {
  /// Searching helps only once the list is longer than a screen.
  static const _searchFrom = 10;

  List<StorageEntry>? _entries;
  final _selected = <String>{};
  var _order = _Order.largest;
  var _query = '';
  var _removing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final entries = await widget.load();
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _selected.retainAll({for (final entry in entries) entry.id});
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _entries ??= const []);
      localFailure(context, error);
    }
  }

  String _orderLabel(_Order order) => switch (order) {
    _Order.largest => localText(context, 'Largest first', 'Terbesar dulu'),
    _Order.oldest => localText(context, 'Oldest first', 'Terlama dulu'),
    _Order.newest => localText(context, 'Newest first', 'Terbaru dulu'),
    _Order.name => localText(context, 'Name', 'Nama'),
  };

  List<StorageEntry> get _shown {
    final query = _query.trim().toLowerCase();
    final never = DateTime.fromMillisecondsSinceEpoch(0);
    return [
      for (final entry in _entries ?? const <StorageEntry>[])
        if (query.isEmpty || entry.title.toLowerCase().contains(query)) entry,
    ]..sort(
      (a, b) => switch (_order) {
        _Order.largest => b.bytes.compareTo(a.bytes),
        _Order.oldest => (a.date ?? never).compareTo(b.date ?? never),
        _Order.newest => (b.date ?? never).compareTo(a.date ?? never),
        _Order.name => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
      },
    );
  }

  Future<void> _chooseOrder() async {
    final chosen = await showAppBottomSheet<_Order>(
      context: context,
      builder: (sheet) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppSheetHeader(title: localText(sheet, 'Sort by', 'Urutkan')),
          for (final order in _Order.values)
            ListTile(
              title: Text(_orderLabel(order)),
              trailing: _order == order
                  ? const Icon(FluentIcons.checkmark_24_regular)
                  : null,
              onTap: () => Navigator.pop(sheet, order),
            ),
          SizedBox(height: MediaQuery.paddingOf(sheet).bottom),
        ],
      ),
    );
    if (chosen != null && mounted) setState(() => _order = chosen);
  }

  Future<void> _remove(List<StorageEntry> chosen, int bytes) async {
    final size = formatStorage(bytes);
    if (!await localConfirm(
          context,
          chosen.length == 1
              ? localText(
                  context,
                  'Remove ${chosen.single.title}?',
                  'Hapus ${chosen.single.title}?',
                )
              : localText(
                  context,
                  'Remove ${chosen.length} items?',
                  'Hapus ${chosen.length} item?',
                ),
          localText(
            context,
            'This frees $size. ${widget.warning}',
            'Ini melegakan $size. ${widget.warning}',
          ),
        ) ||
        !mounted) {
      return;
    }
    setState(() => _removing = true);
    try {
      for (final entry in chosen) {
        await entry.remove();
      }
    } catch (error) {
      if (mounted) localFailure(context, error);
    }
    await _load();
    if (mounted) setState(() => _removing = false);
  }

  void _toggle(StorageEntry entry) {
    HapticFeedback.selectionClick();
    setState(() {
      if (!_selected.remove(entry.id)) _selected.add(entry.id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries;
    final shown = _shown;
    final chosen = [
      for (final entry in entries ?? const <StorageEntry>[])
        if (_selected.contains(entry.id)) entry,
    ];
    return Scaffold(
      appBar: detailNavigationAppBar(
        context,
        title: Text(widget.title),
        actions: [
          IconButton(
            tooltip: localText(context, 'Sort by', 'Urutkan'),
            icon: const Icon(FluentIcons.arrow_sort_24_regular),
            onPressed: entries == null ? null : _chooseOrder,
          ),
        ],
      ),
      body: switch (entries) {
        null => const Center(child: CircularProgressIndicator()),
        [] => Emoticons(
          title: localText(
            context,
            'Nothing is stored here',
            'Tidak ada yang tersimpan di sini',
          ),
        ),
        _ => Column(
          children: [
            if (entries.length >= _searchFrom)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: TextField(
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(FluentIcons.search_24_regular),
                    hintText: context.l10n.search,
                  ),
                  onChanged: (value) => setState(() => _query = value),
                ),
              ),
            Expanded(
              child: ListView.builder(
                itemCount: shown.length,
                itemBuilder: (context, index) {
                  final entry = shown[index];
                  return _EntryRow(
                    entry: entry,
                    selected: _selected.contains(entry.id),
                    onTap: _removing ? null : () => _toggle(entry),
                  );
                },
              ),
            ),
          ],
        ),
      },
      bottomNavigationBar: entries == null || entries.isEmpty
          ? null
          : _bottomBar(shown, chosen),
    );
  }

  Widget _bottomBar(List<StorageEntry> shown, List<StorageEntry> chosen) {
    final bytes = chosen.fold(0, (sum, entry) => sum + entry.bytes);
    final all =
        shown.isNotEmpty &&
        shown.every((entry) => _selected.contains(entry.id));
    return Material(
      color: context.theme.colorScheme.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              TextButton(
                onPressed: _removing
                    ? null
                    : () => setState(() {
                        final ids = {for (final entry in shown) entry.id};
                        all ? _selected.removeAll(ids) : _selected.addAll(ids);
                      }),
                child: Text(
                  all
                      ? localText(context, 'Deselect all', 'Batal pilih')
                      : context.l10n.selectAll,
                ),
              ),
              const Spacer(),
              FilledButton(
                onPressed: chosen.isEmpty || _removing
                    ? null
                    : () => _remove(chosen, bytes),
                child: _removing
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        chosen.isEmpty
                            ? context.l10n.remove
                            : '${context.l10n.remove} · '
                                  '${formatStorage(bytes)}',
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({
    required this.entry,
    required this.selected,
    required this.onTap,
  });

  final StorageEntry entry;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final date = entry.date;
    final cover = entry.cover;
    return Semantics(
      selected: selected,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(
            children: [
              Icon(
                selected
                    ? FluentIcons.checkmark_circle_24_filled
                    : FluentIcons.circle_24_regular,
                color: selected
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 14),
              if (cover != null) ...[cover, const SizedBox(width: 12)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        formatStorage(entry.bytes),
                        if (date != null)
                          MaterialLocalizations.of(
                            context,
                          ).formatShortDate(date),
                      ].join(' · '),
                      style: theme.textTheme.bodyMedium,
                    ),
                    if (entry.details.isNotEmpty)
                      Text(
                        entry.details.join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              if (entry.onOpen != null)
                IconButton(
                  tooltip: localText(context, 'Open', 'Buka'),
                  icon: const Icon(FluentIcons.eye_24_regular),
                  onPressed: entry.onOpen,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
