import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/settings/presentation/reader/reader_settings_screen.dart';
import 'package:kuchie/src/features/settings/widgets/settings_group_card/settings_group_card.dart';
import 'package:material_ui/material_ui.dart';

/// iOS groups: the line between rows starts under the text, also for rows
/// that another widget builds, such as Translation on the More tab.
void main() {
  testWidgets('a tinted row built by another widget lines up', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    const text = 16 + SettingsIconTile.size + 14;
    final tinted = SettingsGroupRow(
      icon: Icons.sync,
      title: 'Sync',
      tint: SettingsTint.cyan,
      onTap: () {},
    );
    expect(SettingsGroupRow.textStart(context, tinted), text);
    expect(
      SettingsGroupRow.textStart(
        context,
        const TranslationSettingsRow(tinted: true),
      ),
      text,
      reason: 'Translation on the More tab',
    );
    expect(
      SettingsGroupRow.textStart(context, const TranslationSettingsRow()),
      16,
      reason: 'untinted, as on an inner page',
    );
  });
}
