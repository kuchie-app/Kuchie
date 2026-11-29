import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../sync/controller/server_mode.dart';

/// Where the Local library exists: the iOS app, which embeds the Mihon
/// runtime. A connected Suwayomi server shows its own screens there too
/// (Kuchie 2.1). Other platforms have only the Server collection.
bool get supportsLocalCollection =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

/// Whether the Server collection's runtime (session startup, endpoint
/// resolver, offline storage) and screens run: always where Local isn't
/// supported; on iOS while a connected server answers ([serverModeProvider]).
final serverCollectionRuntimeEnabledProvider = Provider<bool>(
  (ref) => !supportsLocalCollection || ref.watch(serverModeProvider),
);
