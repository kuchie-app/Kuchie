import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../utils/platform/platform_runtime.dart';
import '../../sync/controller/server_mode.dart';

/// Where the Local library exists: the iOS and Android apps, which run
/// extensions themselves. A connected Suwayomi server shows its own screens
/// there too (Kuchie 2.1). Other platforms have only the Server collection.
bool get supportsLocalCollection => isMobileRuntime;

/// Whether the Server collection's runtime (session startup, endpoint
/// resolver, offline storage) and screens run: always where Local isn't
/// supported; on a phone while a connected server answers ([serverModeProvider]).
final serverCollectionRuntimeEnabledProvider = Provider<bool>(
  (ref) => !supportsLocalCollection || ref.watch(serverModeProvider),
);

/// Whether a connected server's screens show, with this iPhone's copy to
/// take their place should it go silent.
final localCopyStandsByProvider = Provider<bool>(
  (ref) => supportsLocalCollection && ref.watch(serverModeProvider),
);
