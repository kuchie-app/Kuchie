import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/settings/widgets/settings_group_card/settings_group_card.dart';
import 'package:kuchie/src/widgets/ios/ios_settings_group_scope.dart';
import 'package:material_ui/material_ui.dart';

/// The iPad's More list is narrow: a long value at a row's end (Sync's
/// "Suwayomi · Just now") must leave the title its room, not wrap it a letter
/// per line.
void main() {
  Future<void> pumpRow(WidgetTester tester, double width) => tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(platform: TargetPlatform.iOS),
      home: Material(
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: SettingsGroupRow(
              icon: Icons.sync,
              title: 'Sync',
              value: 'Suwayomi · Just now, synced a moment ago',
              tint: SettingsTint.cyan,
              onTap: () {},
            ),
          ),
        ),
      ),
    ),
  );

  double lineHeight(WidgetTester tester) =>
      tester.getSize(find.text('Sync')).height;

  testWidgets('a narrow row keeps its title on one line', (tester) async {
    await pumpRow(tester, 800);
    final oneLine = lineHeight(tester);
    await pumpRow(tester, 320);
    expect(lineHeight(tester), oneLine);
  });

  testWidgets('a wide row keeps the value at its usual width', (tester) {
    expect(SettingsValue.fitting(800), 170);
    expect(SettingsValue.fitting(320), 128);
    return Future.value();
  });

  for (final (kind, row) in [
    (
      'group row',
      SettingsGroupRow(
        icon: Icons.sync,
        title: 'Sinkronisasi',
        value: 'Suwayomi',
        tint: SettingsTint.cyan,
        onTap: () {},
      ),
    ),
    (
      'choice',
      IOSSettingsGroupScope(
        child: SettingsChoiceTile(
          title: 'Sinkronisasi',
          value: 'Suwayomi',
          onTap: () {},
        ),
      ),
    ),
  ]) {
    testWidgets('$kind: a word that lacks room is not broken, the value goes '
        'under it', (tester) async {
      Future<void> pump(double width) => tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.iOS),
          home: Material(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: width, child: row),
            ),
          ),
        ),
      );
      Rect title() => tester.getRect(find.text('Sinkronisasi'));
      Rect value() => tester.getRect(find.text('Suwayomi'));

      await pump(600);
      final line = title().height;
      expect(
        value().center.dy,
        moreOrLessEquals(title().center.dy, epsilon: 2),
      );
      expect(value().left, greaterThan(title().right));

      await pump(320);
      expect(title().height, line);
      expect(value().top, greaterThanOrEqualTo(title().bottom));
      expect(value().left, title().left);
      expect(find.byType(SettingsChevron), findsOneWidget);
    });
  }

  testWidgets('on iPhone every row that opens a page has the same arrow', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: const Column(
          children: [
            SettingsChevron(),
            RowChevron(),
            RowChevron(icon: Icons.chevron_right_rounded),
          ],
        ),
      ),
    );
    final arrows = tester.widgetList<Icon>(find.byType(Icon)).toList();
    expect(arrows, hasLength(3));
    expect({
      for (final arrow in arrows) (arrow.icon, arrow.size, arrow.color),
    }, hasLength(1));
  });
}
