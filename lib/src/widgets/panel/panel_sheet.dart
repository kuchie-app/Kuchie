// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_hooks/flutter_hooks.dart' hide useTabController;
import 'package:material_hooks/material_hooks.dart';
import 'package:material_ui/material_ui.dart';

import '../../utils/extensions/custom_extensions.dart';
import '../../utils/motion/reduce_motion.dart';
import '../app_bottom_sheet.dart';
import '../ios/apple_glass_segments.dart';
import 'panel_rows.dart';

/// A panel as high as its cards, with its name and a close button on top.
/// Open it with `toBottomEdge: true`, or through [showPanelSheet].
class PanelSheet extends StatelessWidget {
  const PanelSheet({
    super.key,
    required this.title,
    this.trailing,
    this.note,
    required this.children,
  });

  final String title;
  final Widget? trailing;

  /// A short explanation under the title.
  final String? note;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AppSheetHeader(title: title, trailing: trailing),
      Flexible(
        child: PanelScroll(
          topPadding: 4,
          children: [if (note case final note?) PanelNote(note), ...children],
        ),
      ),
    ],
  );
}

/// Plain text between the cards of a panel.
class PanelNote extends StatelessWidget {
  const PanelNote(this.text, {super.key, this.error = false});

  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Text(
        text,
        style: context.theme.textTheme.bodyMedium?.copyWith(
          color: error ? colors.error : colors.onSurfaceVariant,
        ),
      ),
    );
  }
}

Future<T?> showPanelSheet<T>({
  required BuildContext context,
  required String title,
  String? note,
  Color? barrierColor,
  required List<Widget> Function(BuildContext sheet) cards,
}) => showAppBottomSheet<T>(
  context: context,
  barrierColor: barrierColor,
  toBottomEdge: true,
  builder: (sheet) =>
      PanelSheet(title: title, note: note, children: cards(sheet)),
);

/// Picks one of [options], with [current] ticked.
Future<T?> showPanelChoice<T>({
  required BuildContext context,
  required String title,
  String? note,
  required List<(T value, String label)> options,
  required T current,
  String? Function(T value)? subtitleOf,
}) => showPanelSheet<T>(
  context: context,
  title: title,
  note: note,
  cards: (sheet) => [
    PanelCard(
      children: [
        for (final (value, label) in options)
          PanelCheckRow(
            title: label,
            subtitle: subtitleOf?.call(value),
            chosen: value == current,
            onTap: () => Navigator.pop(sheet, value),
          ),
      ],
    ),
  ],
);

/// Tabs on a panel that is as high as its longest tab, so it never changes
/// height between them.
class PanelTabs extends HookWidget {
  const PanelTabs({
    super.key,
    this.title,
    this.trailingOf,
    required this.labels,
    required this.children,
  }) : assert(labels.length == children.length);

  /// None in a drawer, which has no header.
  final String? title;

  /// What stands beside the close button while a tab is open.
  final Widget? Function(int tab)? trailingOf;
  final List<String> labels;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final controller = useTabController(
      initialLength: labels.length,
      animationDuration: context.reduceMotion
          ? Duration.zero
          : kTabScrollDuration,
    );
    final tab = useListenableSelector(controller, () => controller.index);
    final tabs = TabBar(
      controller: controller,
      tabAlignment: TabAlignment.fill,
      tabs: [for (final label in labels) Tab(text: label)],
    );
    void swipe(DragEndDetails details) {
      final speed = details.primaryVelocity ?? 0;
      if (speed.abs() < 200) return;
      final forward =
          (speed < 0) == (Directionality.of(context) == TextDirection.ltr);
      final next = (tab + (forward ? 1 : -1)).clamp(0, labels.length - 1);
      if (next != tab) controller.animateTo(next);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title case final title?) ...[
          AppSheetHeader(title: title, trailing: trailingOf?.call(tab)),
          AppleGlassSegments(
            labels: labels,
            selectedIndex: tab,
            onSelected: controller.animateTo,
            fallback: tabs,
          ),
        ] else
          tabs,
        Flexible(
          child: GestureDetector(
            onHorizontalDragEnd: swipe,
            // All of them take part in the height.
            child: IndexedStack(index: tab, children: children),
          ),
        ),
      ],
    );
  }
}
