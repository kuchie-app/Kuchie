import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../utils/extensions/custom_extensions.dart';
import '../../../widgets/app_bottom_sheet.dart';
import '../../../widgets/emoticons.dart';
import '../../../widgets/ios/apple_glass_toolbar.dart';
import '../../../widgets/ios/scroll_under_scaffold.dart';
import '../../../widgets/kuchie_face.dart';
import '../../../widgets/search_field.dart';
import '../../../widgets/selection_action_bar.dart';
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

/// Entries to pick and remove, largest first. The bar says how much space the
/// choice frees.
class ManageStorageScreen extends StatefulWidget {
  const ManageStorageScreen({
    super.key,
    required this.title,
    required this.load,
    required this.warning,
    this.onLateRemoval,
  });

  final String title;
  final Future<List<StorageEntry>> Function() load;

  /// What removing means, shown before it happens.
  final String warning;

  /// Called when a removal ends only after the page was left.
  final VoidCallback? onLateRemoval;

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
    // They leave the list at once; what failed comes back with [_load].
    setState(() {
      _removing = true;
      _entries = [
        for (final entry in _entries!)
          if (!chosen.contains(entry)) entry,
      ];
      _selected.clear();
    });
    try {
      for (final entry in chosen) {
        await entry.remove();
      }
    } catch (error) {
      if (mounted) localFailure(context, error);
    }
    if (!mounted) return widget.onLateRemoval?.call();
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
    // A search field over the list stays put, below the bar.
    final searches = (entries?.length ?? 0) >= _searchFrom;
    return ScrollUnderScaffold(
      scrollUnder: !searches,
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
      body: SelectionBarHost(
        selecting: chosen.isNotEmpty,
        onClear: _clear,
        bar: chosen.isEmpty ? null : _bar(shown, chosen),
        child: switch (entries) {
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
              if (searches)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    kAppleGlassSearchBarSpacing,
                    4,
                    16,
                    8,
                  ),
                  child: SearchField(
                    autofocus: false,
                    onChanged: (value) => setState(() => _query = value ?? ''),
                  ),
                ),
              Expanded(
                child: shown.isEmpty
                    ? Emoticons(
                        face: KuchieFace.noResults,
                        title: context.l10n.noResultFound,
                      )
                    : ListTopFade(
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
              ),
            ],
          ),
        },
      ),
    );
  }

  void _clear() => setState(_selected.clear);

  Widget _bar(List<StorageEntry> shown, List<StorageEntry> chosen) {
    final bytes = chosen.fold(0, (sum, entry) => sum + entry.bytes);
    final size = formatStorage(bytes);
    return SelectionActionBar(
      count: chosen.length,
      onClear: _clear,
      onSelectAll: () =>
          setState(() => _selected.addAll([for (final row in shown) row.id])),
      actions: [
        wordedGlassAction(
          context,
          id: 'selection-remove',
          symbol: 'trash',
          icon: FluentIcons.delete_24_regular,
          title: size,
          label: '${context.l10n.remove} · $size',
          color: context.colorScheme.error,
          onPressed: () => _remove(chosen, bytes),
        ),
      ],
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
