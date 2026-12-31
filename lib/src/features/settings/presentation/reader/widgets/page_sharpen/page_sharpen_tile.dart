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
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: PageSharpenSample(level: level),
        ),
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
      ],
    );
  }
}

/// A piece of a page at [level] beside the same piece as it is, sharpened as
/// the reader does it. For Auto, a small page, which it sharpens, and a
/// clear one, which it leaves alone.
class PageSharpenSample extends StatelessWidget {
  const PageSharpenSample({super.key, required this.level});

  final PageSharpen level;

  static const _picture = AssetImage('assets/translation/clean-original.jpg');

  /// The same page as a small scan, enlarged about as much as the reader
  /// enlarges one.
  static const _smallPage = ResizeImage(_picture, width: 170);

  @override
  Widget build(BuildContext context) {
    final off = context.l10n.pageSharpenOff;
    final (left, right) = switch (level) {
      PageSharpen.off => ((_smallPage, off), null),
      PageSharpen.auto => (
        (
          sharpenedPage(_smallPage, PageSharpen.high),
          '${localText(context, 'Small page', 'Halaman kecil')} · '
              '${PageSharpen.high.toLocale(context)}',
        ),
        (
          _picture as ImageProvider,
          '${localText(context, 'Clear page', 'Halaman jernih')} · $off',
        ),
      ),
      _ => (
        (_smallPage as ImageProvider, off),
        (sharpenedPage(_smallPage, level), level.toLocale(context)),
      ),
    };
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        height: 150,
        child: Row(
          spacing: 2,
          children: [
            Expanded(
              child: _Piece(image: left.$1, label: left.$2),
            ),
            if (right case final right?)
              Expanded(
                child: _Piece(image: right.$1, label: right.$2),
              ),
          ],
        ),
      ),
    );
  }
}

class _Piece extends StatelessWidget {
  const _Piece({required this.image, required this.label});

  final ImageProvider image;
  final String label;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      // The lettering in the middle of the picture, at the same place and
      // size in both pieces.
      ClipRect(
        child: OverflowBox(
          maxWidth: 440,
          maxHeight: 275,
          minWidth: 440,
          minHeight: 275,
          alignment: const Alignment(-0.15, 0.28),
          child: Image(
            image: image,
            fit: BoxFit.fill,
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
