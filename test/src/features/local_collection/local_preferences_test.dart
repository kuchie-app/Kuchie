import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/local_collection/data/local_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late LocalPreferences preferences;

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    preferences = LocalPreferences.forTesting();
  });

  Future<void> server(List<String> order, [Set<String> hidden = const {}]) =>
      preferences.followServerCategories(order: order, hidden: hidden);

  group("a connected server's category order", () {
    test('is taken over, also after a rename or delete here', () async {
      await server(['Reading', 'Later', 'Done']);
      expect(preferences.categoryOrder.value, ['Reading', 'Later', 'Done']);
      await preferences.renameCategory('Later', 'Someday');
      await preferences.forgetCategory('Done');
      expect(preferences.categoryOrder.value, ['Reading', 'Someday']);
      await server(['Someday', 'Reading']);
      expect(preferences.categoryOrder.value, ['Someday', 'Reading']);
    });

    test('leaves the one the reader dragged here alone', () async {
      await server(['Reading', 'Later']);
      await preferences.setCategoryOrder(['Later', 'Reading'], dragged: true);
      await server(['Reading', 'Later', 'Done']);
      expect(preferences.categoryOrder.value, ['Later', 'Reading']);
    });

    test('leaves an order made before connecting alone', () async {
      SharedPreferences.setMockInitialValues({
        'local.categories.order': ['Later', 'Reading'],
      });
      await server(['Reading', 'Later']);
      expect(preferences.categoryOrder.value, ['Later', 'Reading']);
    });
  });

  test('a category the server hides or shows again follows here, and one '
      'hidden here stays hidden', () async {
    await preferences.setCategoryHidden('Mine', true);
    await server(['Later', 'Mine'], {'Later'});
    expect(preferences.hiddenCategories.value, {'Mine', 'Later'});
    // Shown here only: the server's next list doesn't hide it again.
    await preferences.setCategoryHidden('Later', false);
    await server(['Later', 'Mine'], {'Later'});
    expect(preferences.hiddenCategories.value, {'Mine'});
    await server(['Later', 'Mine'], {'Later', 'Reading'});
    await server(['Later', 'Mine']);
    expect(preferences.hiddenCategories.value, {'Mine'});
  });
}
