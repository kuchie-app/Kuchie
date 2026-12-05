import 'dart:convert';

import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../features/local_collection/data/local_library_bridge.dart';
import '../../global_providers/global_providers.dart';
import 'webui_meta_codec.dart';
import 'webui_meta_repository.dart';

final webUiSettingsProvider =
    AsyncNotifierProvider<WebUiSettings, Map<String, String>>(
      WebUiSettings.new,
      retry: (_, _) => null,
    );

class WebUiSettings extends AsyncNotifier<Map<String, String>> {
  static const _localKey = 'localWebUiSettings';

  /// A server keeps these settings for all its apps. Local mode has no server
  /// to ask, so the same settings are kept on this device.
  @override
  Future<Map<String, String>> build() async {
    if (ref.watch(localLibraryActiveProvider)) {
      return decodeOfflineMeta(
        ref.watch(sharedPreferencesProvider).getString(_localKey),
      );
    }
    return WebUiMetaRepository(
      ref.watch(graphQlClientProvider),
    ).readGlobalMetas();
  }

  Future<void> write(String key, String value) async {
    final metas = await future;
    if (ref.read(localLibraryActiveProvider)) {
      final next = {...metas, webUiKey(key): value};
      await ref
          .read(sharedPreferencesProvider)
          .setString(_localKey, jsonEncode(next));
      if (ref.mounted) state = AsyncData(next);
      return;
    }
    await WebUiMetaRepository(
      ref.read(graphQlClientProvider),
    ).writeGlobalValue(key, value, metas);
    if (!ref.mounted) return;
    state = AsyncData({
      ...state.requireValue,
      ...planWebUiWrite(metas, key, value).set,
    });
  }
}

final webUiBoolProvider = Provider.family<bool, String>((ref, key) {
  final value = readWebUiValue(
    ref.watch(webUiSettingsProvider).value ?? {},
    key,
  );
  return value == null ? key == 'fuzzySearch' : decodeWebUiBool(value);
});

final downloadAheadLimitProvider = Provider<int>((ref) {
  final value = readWebUiValue(
    ref.watch(webUiSettingsProvider).value ?? {},
    'downloadAheadLimit',
  );
  final limit = value == null ? 0 : decodeWebUiInt(value, defaultValue: 0);
  return limit == 0 ? 0 : limit.clamp(2, 10);
});
