// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/db_keys.dart';
import '../../../../../../constants/enum.dart';
import '../../../../../../routes/navigation.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/theme/brand.dart';
import '../../../../../../widgets/ios/ios_settings_group_scope.dart';
import '../../../../../local_collection/presentation/local_ui.dart';
import '../../../../../manga_book/presentation/reader/sharpen/sharpened_image_provider.dart';
import '../../../../../security/security_settings_screen.dart';
import '../../../../widgets/settings_group_card/settings_group_card.dart';
import '../reader_general_prefs/reader_general_prefs.dart';
import '../reader_setting_tiles.dart';

/// Settings › Reader › Sharpen pages, with a picture of what each level
/// does. On iPhone it is a page of its own that stays open while the levels
/// are tried; elsewhere the picture is under the choices.
class PageSharpenTile extends ConsumerWidget {
  const PageSharpenTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final level =
        ref.watch(pageSharpenKeyProvider) ?? DBKeys.pageSharpen.initial;
    final choose = ref.read(pageSharpenKeyProvider.notifier).update;
    if (IOSSettingsGroupScope.of(context)) {
      return SettingsChoiceTile(
        title: context.l10n.pageSharpen,
        value: level.toLocale(context),
        onTap: () => Navigator.of(
          context,
        ).push(AppPageRoute<void>(builder: (_) => const PageSharpenScreen())),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ReaderChoiceChips<PageSharpen>(
          label: context.l10n.pageSharpen,
          values: PageSharpen.choices,
          selected: level,
          labelOf: (v) => v.toLocale(context),
          onSelected: choose,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: PageSharpenSample(level: level),
        ),
        const _About(),
        const SizedBox(height: 16),
      ],
    );
  }
}

class PageSharpenScreen extends ConsumerWidget {
  const PageSharpenScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final level =
        ref.watch(pageSharpenKeyProvider) ?? DBKeys.pageSharpen.initial;
    return SettingsListPage(
      title: context.l10n.pageSharpen,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: PageSharpenSample(level: level),
        ),
        const SizedBox(height: 20),
        SettingsGroupCard(
          children: [
            for (final choice in PageSharpen.choices)
              SettingsCheckRow(
                title: choice.toLocale(context),
                selected: choice == level,
                onTap: () =>
                    ref.read(pageSharpenKeyProvider.notifier).update(choice),
              ),
          ],
        ),
        const _About(),
      ],
    );
  }
}

/// What Sharpen pages does, and where the reader says it did.
class _About extends StatelessWidget {
  const _About();

  @override
  Widget build(BuildContext context) {
    final name = context.l10n.pageSharpen;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroupFooter(
          localText(
            context,
            'Makes blurry pages crisper, so thin lines and small text are '
                'easier to read. Auto picks the level each page needs.',
            'Membuat halaman yang buram lebih tajam, jadi garis tipis dan teks '
                'kecil lebih mudah dibaca. Otomatis memilih level yang pas '
                'untuk tiap halaman.',
          ),
        ),
        SettingsGroupFooter(
          localText(
            context,
            'While reading, tap $name to see the level of the page on screen.',
            'Saat membaca, ketuk $name untuk melihat level halaman yang '
                'tampil.',
          ),
        ),
      ],
    );
  }
}

/// Two eyes of a manga face seen from close by: one as the page is, the
/// other at [level], sharpened as the reader does it. For Auto, one from a
/// small page, which it sharpens, and one from a clear page, which it leaves
/// alone.
class PageSharpenSample extends StatelessWidget {
  const PageSharpenSample({super.key, required this.level});

  final PageSharpen level;

  static const _smallPage = AssetImage('assets/reader/sharpen-soft.jpg');
  static const _clearPage = AssetImage('assets/reader/sharpen-clear.jpg');

  @override
  Widget build(BuildContext context) {
    final off = context.l10n.pageSharpenOff;
    final (start, end) = switch (level) {
      PageSharpen.off => ((_smallPage, off), null),
      PageSharpen.auto => (
        (
          sharpenedPage(_smallPage, PageSharpen.high),
          '${localText(context, 'Small page', 'Halaman kecil')} · '
              '${PageSharpen.high.toLocale(context)}',
        ),
        (
          _clearPage as ImageProvider,
          '${localText(context, 'Clear page', 'Halaman jernih')} · $off',
        ),
      ),
      _ => (
        (_smallPage as ImageProvider, off),
        (sharpenedPage(_smallPage, level), level.toLocale(context)),
      ),
    };
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: AspectRatio(
          aspectRatio: 370 / 150,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: LayoutBuilder(
              builder: (context, card) => Row(
                spacing: 2,
                children: [
                  Expanded(
                    child: _Piece(
                      image: start.$1,
                      label: start.$2,
                      card: card.biggest,
                      side: end == null
                          ? AlignmentDirectional.center
                          : AlignmentDirectional.centerStart,
                    ),
                  ),
                  if (end != null)
                    Expanded(
                      child: _Piece(
                        image: end.$1,
                        label: end.$2,
                        card: card.biggest,
                        side: AlignmentDirectional.centerEnd,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The part at [side] of a picture as large as the whole [card].
class _Piece extends StatelessWidget {
  const _Piece({
    required this.image,
    required this.label,
    required this.card,
    required this.side,
  });

  final ImageProvider image;
  final String label;
  final Size card;
  final AlignmentGeometry side;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      ClipRect(
        child: OverflowBox(
          minWidth: card.width,
          maxWidth: card.width,
          minHeight: card.height,
          maxHeight: card.height,
          alignment: side,
          child: Image(
            image: image,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            excludeFromSemantics: true,
          ),
        ),
      ),
      PositionedDirectional(
        start: 8,
        end: 8,
        bottom: 8,
        child: Align(
          alignment: AlignmentDirectional.bottomStart,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: OnImage.scrim,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: OnImage.text, fontSize: 12),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}
