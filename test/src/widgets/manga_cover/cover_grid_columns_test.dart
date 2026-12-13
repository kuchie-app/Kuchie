import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/widgets/manga_cover/grid/cover_grid_columns.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Every cover grid reads one Items per row: 2 upright and 5 sideways on a
/// phone until the reader changes it; the old "Auto" (0) reads as that.
void main() {
  Future<int> columnsAt(
    WidgetTester tester,
    Size size,
    Map<String, Object> saved,
  ) async {
    SharedPreferences.setMockInitialValues(saved);
    final prefs = await SharedPreferences.getInstance();
    late int columns;
    await tester.pumpWidget(
      ProviderScope(
        // A new scope each time, so saved values are read afresh.
        key: UniqueKey(),
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MediaQuery(
          data: MediaQueryData(size: size),
          child: Consumer(
            builder: (context, ref, _) {
              columns = coverGridColumns(context, ref);
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    return columns;
  }

  const phoneUp = Size(402, 874);
  const phoneSide = Size(874, 402);

  testWidgets('a phone defaults to 2 upright and 5 sideways', (tester) async {
    expect(await columnsAt(tester, phoneUp, {}), 2);
    expect(await columnsAt(tester, phoneSide, {}), 5);
  });

  testWidgets('the old Auto reads as the default', (tester) async {
    final auto = {
      'flutter.libraryPortraitColumns': 0,
      'flutter.libraryLandscapeColumns': 0,
    };
    expect(await columnsAt(tester, phoneUp, auto), 2);
    expect(await columnsAt(tester, phoneSide, auto), 5);
  });

  testWidgets('a chosen count wins in its own orientation', (tester) async {
    final chosen = {
      'flutter.libraryPortraitColumns': 3,
      'flutter.libraryLandscapeColumns': 6,
    };
    expect(await columnsAt(tester, phoneUp, chosen), 3);
    expect(await columnsAt(tester, phoneSide, chosen), 6);
  });

  testWidgets('a tablet fits 190-wide cards by default', (tester) async {
    expect(await columnsAt(tester, const Size(820, 1180), {}), 4);
    expect(await columnsAt(tester, const Size(1180, 820), {}), 6);
  });
}
