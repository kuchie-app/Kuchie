// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../utils/misc/toast/toast.dart';
import '../../../../../../widgets/faq_card.dart';
import '../../../../../../widgets/ios/ios_settings_group_scope.dart';
import '../../../../../local_collection/presentation/local_ui.dart';
import '../../../../search/settings_search_registry.dart';
import '../../../../widgets/settings_group_card/settings_group_card.dart';

/// Reports how far a long backup step is: [done] of [total]. False once the
/// reader stopped it: the step should end without a file.
typedef MihonBackupProgress = bool Function(int done, int total);

/// Runs one Mihon backup action and returns what to tell the reader, or null
/// to say nothing (cancelled, or the failure was already shown).
typedef MihonBackupAction =
    Future<String?> Function(
      BuildContext context,
      MihonBackupProgress progress,
    );

/// Mihon's `.tachibk` backups, the same two rows in Local and Server mode:
/// each mode brings its own way of making and reading the file.
class MihonBackupSection extends StatelessWidget {
  const MihonBackupSection({
    super.key,
    required this.onCreate,
    required this.onImport,
    this.importTrailing,
    this.server = false,
  });

  final MihonBackupAction onCreate;
  final MihonBackupAction onImport;

  /// The server makes and restores the file itself.
  final bool server;

  /// See [BackupActionsCard.importTrailing].
  final Widget? importTrailing;

  @override
  Widget build(BuildContext context) {
    return BackupActionsCard(
      createIcon: FluentIcons.archive_24_regular,
      createTitle: localText(
        context,
        'Create Mihon backup',
        'Buat cadangan Mihon',
      ),
      createSubtitle: localText(
        context,
        'A .tachibk file Mihon can restore',
        'File .tachibk yang bisa dipulihkan Mihon',
      ),
      importIcon: FluentIcons.arrow_download_24_regular,
      importTitle: localText(
        context,
        'Import Mihon backup',
        'Impor cadangan Mihon',
      ),
      importSubtitle: server
          ? localText(
              context,
              'Restore a .tachibk from Mihon',
              'Pulihkan file .tachibk dari Mihon',
            )
          : localText(
              context,
              'Adds to your library, removes nothing',
              'Menambah ke library, tidak menghapus apa pun',
            ),
      onCreate: onCreate,
      onImport: onImport,
      importTrailing: importTrailing,
    );
  }
}

/// A row that makes a backup and a row that reads one, each showing its own
/// progress; one runs at a time.
class BackupActionsCard extends ConsumerStatefulWidget {
  const BackupActionsCard({
    super.key,
    required this.createIcon,
    required this.createTitle,
    required this.createSubtitle,
    required this.importIcon,
    required this.importTitle,
    required this.importSubtitle,
    required this.onCreate,
    required this.onImport,
    this.importTrailing,
    this.createHighlight,
    this.importHighlight,
  });

  final IconData createIcon;
  final String createTitle;
  final String createSubtitle;
  final IconData importIcon;
  final String importTitle;
  final String importSubtitle;
  final MihonBackupAction onCreate;
  final MihonBackupAction onImport;

  /// Shown after the import row once [onImport] returns, for work that goes
  /// on elsewhere (a server restore).
  final Widget? importTrailing;

  /// The settings search ids of the rows, if search opens them.
  final String? createHighlight;
  final String? importHighlight;

  @override
  ConsumerState<BackupActionsCard> createState() => _BackupActionsCardState();
}

class _BackupActionsCardState extends ConsumerState<BackupActionsCard> {
  // Null when idle; (0, 0) while working without a count.
  (int, int)? _creating;
  (int, int)? _importing;

  // The backup being made; a stopped one is let go at once and ends unseen
  // once its current source answers.
  Object? _createRun;

  bool get _busy => _creating != null || _importing != null;

  Future<void> _run(
    MihonBackupAction action,
    void Function((int, int)? state) set, {
    bool create = false,
  }) async {
    if (_busy) return;
    final run = Object();
    if (create) _createRun = run;
    bool live() => !create || identical(_createRun, run);
    setState(() => set((0, 0)));
    String? message;
    try {
      message = await action(context, (done, total) {
        if (!mounted || !live()) return false;
        setState(() => set((done, total)));
        return true;
      });
    } catch (error) {
      if (mounted && live()) localFailure(context, error);
    } finally {
      if (mounted && live()) setState(() => set(null));
    }
    if (message != null && mounted && live()) {
      ref.read(toastProvider)?.show(message);
    }
  }

  void _stopCreating() => setState(() {
    _createRun = null;
    _creating = null;
  });

  Widget _highlight(String? id, Widget row) =>
      id == null ? row : SettingsHighlightTarget(id: id, child: row);

  @override
  Widget build(BuildContext context) {
    return SettingsGroupCard(
      children: [
        _highlight(
          widget.createHighlight,
          _Row(
            icon: widget.createIcon,
            title: widget.createTitle,
            subtitle: switch (_creating) {
              null => widget.createSubtitle,
              (0, 0) => localText(context, 'Preparing…', 'Menyiapkan…'),
              (final done, final total) => localText(
                context,
                'Checking chapters $done of $total',
                'Memeriksa chapter $done dari $total',
              ),
            },
            progress: _creating,
            // Asking each source can take minutes in a big library.
            busyTrailing: switch (_creating) {
              (final done, final total) when done < total => TextButton(
                onPressed: _stopCreating,
                child: Text(localText(context, 'Stop', 'Hentikan')),
              ),
              _ => null,
            },
            onTap: () => _run(
              widget.onCreate,
              (state) => _creating = state,
              create: true,
            ),
          ),
        ),
        _highlight(
          widget.importHighlight,
          _Row(
            icon: widget.importIcon,
            title: widget.importTitle,
            subtitle: _importing != null
                ? localText(context, 'Importing…', 'Mengimpor…')
                : widget.importSubtitle,
            progress: _importing,
            trailing: widget.importTrailing,
            onTap: () => _run(widget.onImport, (state) => _importing = state),
          ),
        ),
      ],
    );
  }
}

/// A settings row whose icon turns into a progress ring while it works, so
/// the title keeps its width, and whose subtitle says what it is doing.
class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.progress,
    required this.onTap,
    this.trailing,
    this.busyTrailing,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final (int, int)? progress;
  final Widget? trailing;

  /// Shown at the end while the row works.
  final Widget? busyTrailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // iOS Settings: no icon at rest; the ring still shows while it works.
    final ios = IOSSettingsGroupScope.of(context);
    return ListTile(
      leading: switch (progress) {
        null when ios => null,
        null => Icon(
          icon,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        (final done, final total) => SizedBox.square(
          dimension: 24,
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              value: total == 0 ? null : done / total,
            ),
          ),
        ),
      },
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: progress != null
          ? busyTrailing
          : trailing ??
                (ios
                    ? const SettingsChevron()
                    : const Icon(FluentIcons.chevron_right_24_regular)),
      onTap: onTap,
    );
  }
}

/// What a Mihon backup carries, for the bottom of a Backup page.
class MihonBackupFaq extends StatelessWidget {
  const MihonBackupFaq({super.key, this.server = false});

  /// The server makes and restores the file itself.
  final bool server;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsGroupHeading(
          label: localText(context, 'Common questions', 'Pertanyaan umum'),
        ),
        FaqCard(items: server ? _serverItems(context) : _localItems(context)),
      ],
    );
  }

  List<(String, String)> _serverItems(BuildContext context) => [
    (
      localText(
        context,
        'How does a Mihon backup differ?',
        'Apa beda cadangan Mihon?',
      ),
      localText(
        context,
        'It holds the library only: series, categories, chapters, tracking '
            'and history. The regular backup can also hold the server and '
            'app settings.',
        'Isinya hanya library: seri, kategori, chapter, tracking, dan '
            'riwayat. Cadangan biasa juga bisa menyimpan pengaturan server '
            'dan aplikasi.',
      ),
    ),
    (
      localText(
        context,
        'What if an extension is missing?',
        'Bagaimana kalau ekstensinya belum terpasang?',
      ),
      localText(
        context,
        'Before restoring, the server lists the sources it lacks. Install '
            'them first to keep those series.',
        'Sebelum memulihkan, server menampilkan source yang belum ada. Pasang '
            'dulu supaya seri itu ikut.',
      ),
    ),
  ];

  List<(String, String)> _localItems(BuildContext context) => [
    (
      localText(
        context,
        'What does a Mihon backup keep?',
        'Apa saja yang ada di cadangan Mihon?',
      ),
      localText(
        context,
        'Library, categories, read and bookmarked chapters, reading '
            'history, notes, and the titles and genres you see. '
            'Ratings, chosen covers, alternative titles and imported '
            'files are left out.',
        'Library, kategori, chapter yang dibaca dan ditandai, riwayat '
            'baca, catatan, serta judul dan genre yang kamu lihat. '
            'Rating, cover pilihan, judul alternatif, dan file impor '
            'tidak ikut.',
      ),
    ),
    (
      localText(
        context,
        'Does importing remove anything?',
        'Apakah impor menghapus sesuatu?',
      ),
      localText(
        context,
        'No. The backup is added to what is here: read marks and '
            'bookmarks are only added, the newer progress wins, and '
            'notes fill only empty ones. Trackers are not imported.',
        'Tidak. Isi cadangan ditambahkan ke yang sudah ada: tanda baca '
            'dan penanda hanya ditambah, progres yang lebih baru '
            'dipakai, dan catatan hanya mengisi yang kosong. Tracker '
            'tidak diimpor.',
      ),
    ),
    (
      localText(
        context,
        'What if an extension is missing?',
        'Bagaimana kalau ekstensinya belum terpasang?',
      ),
      localText(
        context,
        'The series still joins the library, says which extension it '
            'needs, and keeps its read marks for your next Mihon backup. '
            'Install that extension and it becomes a regular series.',
        'Seri tetap masuk library, menyebut ekstensi yang dibutuhkan, dan '
            'tanda bacanya tetap ikut di cadangan Mihon berikutnya. Pasang '
            'ekstensi itu, lalu seri menjadi seri biasa.',
      ),
    ),
  ];
}
