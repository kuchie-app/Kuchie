import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/constants/app_theme.dart';
import 'package:kuchie/src/utils/theme/app_theme_builder.dart';
import 'package:kuchie/src/widgets/compact_switch.dart';
import 'package:kuchie/src/widgets/ios/ios_settings_group_scope.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('the thumb of an iOS switch shows on a white track', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    for (final (color, thumb) in [
      (const Color(0xFFFFFFFF), const Color(0xFF000000)),
      (const Color(0xFF34C759), null),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(
            theme: AppTheme.custom,
            brightness: Brightness.dark,
            customSeed: color,
            amoled: true,
          ),
          home: Material(
            child: IOSSettingsGroupScope(
              child: Column(
                children: [
                  CompactSwitch(value: true, onChanged: (_) {}),
                  CompactSwitchListTile(value: true, onChanged: (_) {}),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final controls = tester.widgetList<Switch>(find.byType(Switch));
      expect(controls, hasLength(2));
      for (final control in controls) {
        expect(control.activeTrackColor, color);
        expect(control.activeThumbColor, thumb);
      }
    }
    debugDefaultTargetPlatformOverride = null;
  });
}
