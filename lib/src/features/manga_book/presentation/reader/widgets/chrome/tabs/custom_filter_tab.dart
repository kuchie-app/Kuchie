// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../../constants/db_keys.dart';
import '../../../../../../../constants/enum.dart';
import '../../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../../widgets/panel/panel_rows.dart';
import '../../../../../../settings/presentation/reader/widgets/reader_general_prefs/reader_general_prefs.dart';
import '../../../controller/reader_preview_channel.dart';
import '../../../controller/reader_settings_model.dart';

int _argbChannel(int argb, int shift) => (argb >> shift) & 0xFF;

int _withArgbChannel(int argb, int shift, int value) =>
    (argb & ~(0xFF << shift)) | (value << shift);

/// Make transparent tints visible when a colour channel changes; alpha edits keep their chosen value.
int _ensureVisibleAlpha(int argb, int shift) =>
    (shift != 24 && _argbChannel(argb, 24) == 0)
    ? _withArgbChannel(argb, 24, 255)
    : argb;

class CustomFilterTab extends ConsumerWidget {
  const CustomFilterTab({super.key, required this.mangaId, this.localSeriesId});

  final int mangaId;
  final String? localSeriesId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(
      readerSettingsModelProvider(mangaId, localSeriesId: localSeriesId),
    );
    final model = ref.read(
      readerSettingsModelProvider(
        mangaId,
        localSeriesId: localSeriesId,
      ).notifier,
    );

    return PanelScroll(
      children: [
        PanelCard(
          children: [
            PanelSwitchRow(
              title: context.l10n.customBrightness,
              value: settings.customBrightness,
              onChanged: model.setCustomBrightness,
            ),
            if (settings.customBrightness)
              _PreviewSlider(
                semanticLabel: context.l10n.customBrightness,
                min: -75,
                max: 100,
                channel: readerBrightnessPreview,
                valueOf: (draft) => draft ?? settings.customBrightnessValue,
                onDrag: (v) => readerBrightnessPreview.value = v,
                onCommit: (v) {
                  model.setCustomBrightnessValue(v);
                  readerBrightnessPreview.value = null;
                },
              ),
            PanelSwitchRow(
              title: context.l10n.customColorFilter,
              value: settings.customColorFilter,
              onChanged: model.setCustomColorFilter,
            ),
            if (settings.customColorFilter) ...[
              for (final (title, shift) in [
                (context.l10n.colorFilterRed, 16),
                (context.l10n.colorFilterGreen, 8),
                (context.l10n.colorFilterBlue, 0),
                (context.l10n.colorFilterAlpha, 24),
              ])
                _PreviewSlider(
                  title: title,
                  min: 0,
                  max: 255,
                  channel: readerColorFilterPreview,
                  valueOf: (draft) =>
                      _argbChannel(draft ?? settings.colorFilterValue, shift),
                  onDrag: (v) =>
                      readerColorFilterPreview.value = _ensureVisibleAlpha(
                        _withArgbChannel(
                          readerColorFilterPreview.value ??
                              settings.colorFilterValue,
                          shift,
                          v,
                        ),
                        shift,
                      ),
                  onCommit: (v) {
                    model.setColorFilterValue(
                      _ensureVisibleAlpha(
                        _withArgbChannel(
                          readerColorFilterPreview.value ??
                              settings.colorFilterValue,
                          shift,
                          v,
                        ),
                        shift,
                      ),
                    );
                    readerColorFilterPreview.value = null;
                  },
                ),
              PanelMenuRow<ColorFilterBlendMode>(
                title: context.l10n.colorFilterBlendMode,
                options: [
                  for (final mode in ColorFilterBlendMode.values)
                    (mode, mode.toLocale(context)),
                ],
                value: settings.colorFilterBlendMode,
                onChanged: model.setColorFilterBlendMode,
              ),
            ],
            PanelSwitchRow(
              title: context.l10n.grayscale,
              value: settings.grayscale,
              onChanged: model.setGrayscale,
            ),
            PanelSwitchRow(
              title: context.l10n.invertedColors,
              value: settings.invertedColors,
              onChanged: model.setInvertedColors,
            ),
          ],
        ),
        if (!kIsWeb) ...[
          PanelHeading(context.l10n.pageSharpen),
          PanelCard(
            children: [
              PanelSegmentRow<PageSharpen>(
                options: [
                  for (final level in PageSharpen.choices)
                    (level, level.toLocale(context)),
                ],
                value:
                    ref.watch(pageSharpenKeyProvider) ??
                    DBKeys.pageSharpen.initial,
                onChanged: ref.read(pageSharpenKeyProvider.notifier).update,
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Dragging repaints the overlay only; the setting is saved on letting go.
class _PreviewSlider extends StatelessWidget {
  const _PreviewSlider({
    this.title,
    this.semanticLabel,
    required this.min,
    required this.max,
    required this.channel,
    required this.valueOf,
    required this.onDrag,
    required this.onCommit,
  });

  final String? title;
  final String? semanticLabel;
  final int min;
  final int max;
  final ValueNotifier<int?> channel;
  final int Function(int? draft) valueOf;
  final ValueChanged<int> onDrag;
  final ValueChanged<int> onCommit;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int?>(
    valueListenable: channel,
    builder: (context, draft, _) => PanelSliderRow(
      title: title,
      semanticLabel: semanticLabel,
      value: valueOf(draft).toDouble(),
      min: min.toDouble(),
      max: max.toDouble(),
      divisions: max - min,
      labelOf: (value) => '${value.round()}',
      onChanged: (v) => onDrag(v.round()),
      onChangeEnd: (v) => onCommit(v.round()),
    ),
  );
}
