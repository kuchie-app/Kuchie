import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/utils/webui_meta/webui_meta_codec.dart';
import 'package:kuchie/src/utils/webui_meta/webui_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('Local mode keeps the shared settings on this device', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    // No GraphQL client: Local mode has no server to ask.
    ProviderContainer open() {
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          localLibraryActiveProvider.overrideWithValue(true),
          graphQlClientProvider.overrideWith(
            (ref) => throw StateError('asked the server'),
          ),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    final first = open();
    await first.read(webUiSettingsProvider.future);
    expect(first.read(webUiBoolProvider('fuzzySearch')), isTrue);
    expect(first.read(webUiBoolProvider('hideLibraryEntries')), isFalse);

    await first
        .read(webUiSettingsProvider.notifier)
        .write('hideLibraryEntries', encodeWebUiBool(true));
    expect(first.read(webUiBoolProvider('hideLibraryEntries')), isTrue);

    final reopened = open();
    await reopened.read(webUiSettingsProvider.future);
    expect(reopened.read(webUiBoolProvider('hideLibraryEntries')), isTrue);
  });
}
