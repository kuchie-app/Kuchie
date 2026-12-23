// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at http://mozilla.org/MPL/2.0/.

part of 'android_web_page.dart';

/// What the reader chose for a site and for the page menu.
class _WebSitePreferences {
  _WebSitePreferences(this._store);

  final SharedPreferences _store;

  static const _sitesKey = 'kuchie.webview.sites';
  static const _orderKey = 'kuchie.webview.menu.order';
  static const _hiddenKey = 'kuchie.webview.menu.hidden';

  late final Map<String, Object?> _sites = () {
    try {
      return jsonDecode(_store.getString(_sitesKey) ?? '{}')
          as Map<String, Object?>;
    } on FormatException {
      return <String, Object?>{};
    }
  }();

  Map<String, Object?> _site(String host) =>
      _sites[host] as Map<String, Object?>? ?? const {};

  bool desktop(String host) => _site(host)['desktop'] == true;
  double zoom(String host) => (_site(host)['zoom'] as num? ?? 1).toDouble();

  void setDesktop(String host, bool desktop) =>
      _set(host, 'desktop', desktop ? true : null);
  void setZoom(String host, double zoom) =>
      _set(host, 'zoom', (zoom - 1).abs() < .001 ? null : zoom);

  void _set(String host, String name, Object? value) {
    if (host.isEmpty) return;
    final site = {..._site(host), name: value}
      ..removeWhere((_, v) => v == null);
    if (site.isEmpty) {
      _sites.remove(host);
    } else {
      _sites[host] = site;
    }
    unawaited(_store.setString(_sitesKey, jsonEncode(_sites)));
  }

  List<_MenuAction> get menuOrder {
    final order = _store.getStringList(_orderKey) ?? const [];
    return [
      for (final name in order) ?_MenuAction.optional.asNameMap()[name],
      ..._MenuAction.optional.where((row) => !order.contains(row.name)),
    ];
  }

  Set<String> get hidden => {...?_store.getStringList(_hiddenKey)};

  void setMenu(List<_MenuAction> order, Set<String> hidden) {
    unawaited(
      _store.setStringList(_orderKey, [for (final row in order) row.name]),
    );
    unawaited(_store.setStringList(_hiddenKey, [...hidden]));
  }

  void resetMenu() {
    unawaited(_store.remove(_orderKey));
    unawaited(_store.remove(_hiddenKey));
  }
}

enum _MenuAction {
  translate(Icons.translate_rounded),
  pageZoom(Icons.zoom_in_rounded),
  findOnPage(Icons.find_in_page_outlined),
  connection(Icons.lock_outline_rounded),
  requestDesktop(Icons.desktop_windows_outlined),
  siteSettings(Icons.tune_rounded),
  reportIssue(Icons.feedback_outlined),
  forward(Icons.arrow_forward_rounded),
  share(Icons.share_outlined),
  openInBrowser(Icons.open_in_browser_rounded),
  reload(Icons.refresh_rounded),
  serverWebView(Icons.dns_outlined),
  customize(Icons.edit_note_rounded);

  const _MenuAction(this.icon);

  final IconData icon;

  /// The rows the reader may move and hide.
  static final optional = values.sublist(0, forward.index);

  String label(BuildContext context) {
    final l10n = context.l10n;
    return switch (this) {
      translate => localText(
        context,
        'Translate Website…',
        'Terjemahkan Situs…',
      ),
      pageZoom => l10n.webViewPageZoom,
      findOnPage => l10n.webViewFindOnPage,
      connection => localText(
        context,
        'Connection Security Details',
        'Detail Keamanan Koneksi',
      ),
      requestDesktop => l10n.webViewRequestDesktop,
      siteSettings => localText(
        context,
        'Website Settings…',
        'Pengaturan Situs…',
      ),
      reportIssue => localText(
        context,
        'Report Website Issue',
        'Laporkan Masalah Situs',
      ),
      forward => MaterialLocalizations.of(context).nextPageTooltip,
      share => l10n.share,
      openInBrowser => l10n.openInBrowser,
      reload => l10n.reload,
      serverWebView => l10n.openServerWebView,
      customize => localText(context, 'Customize Menu', 'Atur Menu'),
    };
  }
}

/// The page's menu: a row of icons as in Chrome, then the page's own rows.
class _PageMenu extends StatelessWidget {
  const _PageMenu({
    required this.sites,
    required this.canGoForward,
    required this.enabled,
    required this.desktop,
    required this.canRequestDesktop,
    required this.translated,
    required this.translating,
    required this.secure,
    required this.hasServerWebView,
    required this.onSelected,
  });

  final _WebSitePreferences sites;
  final bool canGoForward;
  final bool enabled;
  final bool desktop;
  final bool canRequestDesktop;
  final bool translated;
  final bool translating;
  final bool secure;
  final bool hasServerWebView;
  final ValueChanged<_MenuAction> onSelected;

  @override
  Widget build(BuildContext context) => PopupMenuButton<_MenuAction>(
    tooltip: context.l10n.webViewPageMenu,
    icon: const Icon(Icons.more_vert_rounded),
    onSelected: onSelected,
    itemBuilder: (context) {
      final hidden = sites.hidden;
      return [
        _IconRow(
          actions: const [
            _MenuAction.forward,
            _MenuAction.share,
            _MenuAction.openInBrowser,
          ],
          isEnabled: (action) => action != _MenuAction.forward || canGoForward,
        ),
        const PopupMenuDivider(),
        for (final row in sites.menuOrder)
          if (!hidden.contains(row.name)) _row(context, row),
        const PopupMenuDivider(),
        if (hasServerWebView) _row(context, _MenuAction.serverWebView),
        _row(context, _MenuAction.customize),
      ];
    },
  );

  PopupMenuItem<_MenuAction> _row(BuildContext context, _MenuAction row) {
    final usable = switch (row) {
      _MenuAction.translate => enabled && !translating,
      _MenuAction.requestDesktop => enabled && canRequestDesktop,
      _MenuAction.reportIssue ||
      _MenuAction.siteSettings ||
      _MenuAction.serverWebView ||
      _MenuAction.customize => true,
      _ => enabled,
    };
    return PopupMenuItem(
      value: row,
      enabled: usable,
      child: Row(
        spacing: 16,
        children: [
          Icon(
            row == _MenuAction.connection && !secure
                ? Icons.lock_open_rounded
                : row.icon,
          ),
          Expanded(
            child: Text(
              row == _MenuAction.translate && translated
                  ? localText(context, 'Show Original', 'Tampilkan Aslinya')
                  : row.label(context),
            ),
          ),
          if (row == _MenuAction.requestDesktop && desktop)
            const Icon(Icons.check_rounded, size: 20),
        ],
      ),
    );
  }
}

class _IconRow extends PopupMenuEntry<_MenuAction> {
  const _IconRow({required this.actions, required this.isEnabled});

  final List<_MenuAction> actions;
  final bool Function(_MenuAction action) isEnabled;

  @override
  double get height => 56;

  @override
  bool represents(_MenuAction? value) => false;

  @override
  State<_IconRow> createState() => _IconRowState();
}

class _IconRowState extends State<_IconRow> {
  @override
  Widget build(BuildContext context) => SizedBox(
    height: widget.height,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        for (final action in widget.actions)
          IconButton(
            tooltip: action.label(context),
            icon: Icon(action.icon),
            onPressed: widget.isEnabled(action)
                ? () => Navigator.pop(context, action)
                : null,
          ),
      ],
    ),
  );
}

const _zoomSteps = [.5, .75, .85, 1.0, 1.15, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0];

class _ZoomSteps extends StatelessWidget {
  const _ZoomSteps({required this.zoom, required this.onZoom});

  final double zoom;
  final ValueChanged<double> onZoom;

  @override
  Widget build(BuildContext context) {
    final smaller = _zoomSteps.where((step) => step < zoom - .001).lastOrNull;
    final larger = _zoomSteps.where((step) => step > zoom + .001).firstOrNull;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: context.l10n.webViewZoomOut,
          icon: const Icon(Icons.remove_rounded),
          onPressed: smaller == null ? null : () => onZoom(smaller),
        ),
        TextButton(
          onPressed: () => onZoom(1),
          child: Text('${(zoom * 100).round()}%'),
        ),
        IconButton(
          tooltip: context.l10n.webViewZoomIn,
          icon: const Icon(Icons.add_rounded),
          onPressed: larger == null ? null : () => onZoom(larger),
        ),
      ],
    );
  }
}

class _SiteSettingsSheet extends StatefulWidget {
  const _SiteSettingsSheet({
    required this.host,
    required this.sites,
    required this.canRequestDesktop,
    required this.onDesktop,
    required this.onZoom,
    required this.onClear,
  });

  final String host;
  final _WebSitePreferences sites;
  final bool canRequestDesktop;
  final VoidCallback onDesktop;
  final VoidCallback onZoom;
  final Future<void> Function() onClear;

  @override
  State<_SiteSettingsSheet> createState() => _SiteSettingsSheetState();
}

class _SiteSettingsSheetState extends State<_SiteSettingsSheet> {
  var _cleared = false;

  Future<void> _clear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          localText(context, 'Clear Website Data', 'Hapus Data Situs'),
        ),
        content: Text(
          localText(
            context,
            'Signs you out of this site, for its extension too.',
            'Anda keluar dari situs ini, juga untuk extension-nya.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(localText(context, 'Clear', 'Hapus')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.onClear();
    if (mounted) setState(() => _cleared = true);
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 12),
        child: Text(widget.host, style: context.textTheme.titleLarge),
      ),
      SwitchListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 24),
        secondary: Icon(_MenuAction.requestDesktop.icon),
        title: Text(context.l10n.webViewRequestDesktop),
        value: widget.sites.desktop(widget.host),
        onChanged: widget.canRequestDesktop
            ? (value) {
                setState(() => widget.sites.setDesktop(widget.host, value));
                widget.onDesktop();
              }
            : null,
      ),
      ListTile(
        contentPadding: const EdgeInsets.only(left: 24, right: 12),
        leading: Icon(_MenuAction.pageZoom.icon),
        title: Text(context.l10n.webViewPageZoom),
        trailing: _ZoomSteps(
          zoom: widget.sites.zoom(widget.host),
          onZoom: (zoom) {
            setState(() => widget.sites.setZoom(widget.host, zoom));
            widget.onZoom();
          },
        ),
      ),
      ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 24),
        leading: const Icon(Icons.delete_outline_rounded),
        iconColor: context.theme.colorScheme.error,
        textColor: context.theme.colorScheme.error,
        enabled: !_cleared,
        title: Text(
          _cleared
              ? localText(
                  context,
                  'Website Data Cleared',
                  'Data Situs Terhapus',
                )
              : localText(context, 'Clear Website Data', 'Hapus Data Situs'),
        ),
        onTap: _clear,
      ),
      const SizedBox(height: 8),
    ],
  );
}

class _CustomizeMenuSheet extends StatefulWidget {
  const _CustomizeMenuSheet({required this.sites});

  final _WebSitePreferences sites;

  @override
  State<_CustomizeMenuSheet> createState() => _CustomizeMenuSheetState();
}

class _CustomizeMenuSheetState extends State<_CustomizeMenuSheet> {
  late var _order = widget.sites.menuOrder;
  late var _hidden = widget.sites.hidden;

  void _save() => widget.sites.setMenu(_order, _hidden);

  @override
  Widget build(BuildContext context) => Flexible(
    child: ReorderableListView(
      shrinkWrap: true,
      buildDefaultDragHandles: false,
      header: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 12, 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                _MenuAction.customize.label(context),
                style: context.textTheme.titleLarge,
              ),
            ),
            TextButton(
              onPressed: () {
                widget.sites.resetMenu();
                setState(() {
                  _order = _MenuAction.optional.toList();
                  _hidden = {};
                });
              },
              child: Text(context.l10n.reset),
            ),
          ],
        ),
      ),
      onReorderItem: (from, to) {
        setState(() => _order.insert(to, _order.removeAt(from)));
        _save();
      },
      children: [
        for (final (index, row) in _order.indexed)
          CheckboxListTile(
            key: ValueKey(row),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            title: Text(row.label(context)),
            secondary: ReorderableDragStartListener(
              index: index,
              child: const Padding(
                padding: EdgeInsets.all(12),
                child: Icon(Icons.drag_handle_rounded),
              ),
            ),
            value: !_hidden.contains(row.name),
            onChanged: (shown) {
              setState(
                () => shown == true
                    ? _hidden.remove(row.name)
                    : _hidden.add(row.name),
              );
              _save();
            },
          ),
      ],
    ),
  );
}
