import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoSlidingSegmentedControl;
import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/settings/presentation/reader/widgets/reader_setting_tiles.dart';
import 'package:material_ui/material_ui.dart';

/// The iOS segmented control of the reader settings pages: in light mode a
/// grey track and a thumb lighter than it, as iOS draws it; dark unchanged.
void main() {
  Future<CupertinoSlidingSegmentedControl<int>> pump(
    WidgetTester tester,
    Brightness brightness,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.iOS, brightness: brightness),
        home: Scaffold(
          body: ReaderSettingSegments<bool>(
            values: const [true, false],
            selected: true,
            labelOf: (v) => v ? 'Paged' : 'Webtoon',
            onSelected: (_) {},
          ),
        ),
      ),
    );
    return tester.widget(find.byType(CupertinoSlidingSegmentedControl<int>));
  }

  testWidgets('light: the thumb is lighter than the track', (tester) async {
    final control = await pump(tester, Brightness.light);
    final page = Theme.of(
      tester.element(find.byType(ReaderSettingSegments<bool>)),
    ).colorScheme.surface;
    final track = Color.alphaBlend(control.backgroundColor, page);
    expect(
      control.thumbColor.computeLuminance(),
      greaterThan(track.computeLuminance()),
    );
    // The track is a grey, not the white of the cards.
    expect(track.computeLuminance(), lessThan(page.computeLuminance()));
  });

  testWidgets('dark: the thumb is lighter than the track', (tester) async {
    final control = await pump(tester, Brightness.dark);
    final scheme = Theme.of(
      tester.element(find.byType(ReaderSettingSegments<bool>)),
    ).colorScheme;
    expect(control.backgroundColor, scheme.surfaceContainerHigh);
    expect(
      control.thumbColor.computeLuminance(),
      greaterThan(control.backgroundColor.computeLuminance()),
    );
  });
}
