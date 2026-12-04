import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../local_collection/data/local_collection_providers.dart';
import '../data/suwayomi/suwayomi_backend.dart';
import '../data/suwayomi/suwayomi_identity.dart';
import '../data/suwayomi/suwayomi_library_reader.dart';
import '../data/suwayomi/suwayomi_reachability.dart';
import '../data/suwayomi/suwayomi_sync_client.dart';
import '../data/sync_state_store.dart';
import 'extension_sync.dart';

/// Which way the first sync goes (design 3.3).
enum ConnectBranch {
  /// Nothing on this iPhone yet: copy the server's library.
  localEmpty,

  /// Nothing on the server yet: send this iPhone's library, or keep it apart
  /// and start empty there.
  remoteEmpty,

  /// Both have the same library: just sync.
  allMatched,

  /// Both have series the other doesn't: the reader chooses.
  differs,
}

/// The connect report. Nothing has been written when it exists.
class ConnectAnalysis {
  const ConnectAnalysis({
    required this.serverAddress,
    required this.localCount,
    required this.remoteCount,
    required this.match,
    this.extensions,
  });

  final String serverAddress;
  final int localCount;
  final int remoteCount;
  final SeriesMatch match;

  /// How the extensions differ; null when the server's couldn't be read.
  /// Starting sync installs the server's on this iPhone, so both read the
  /// same series (design 3.5).
  final ExtensionSuggestions? extensions;

  /// Extensions the first sync installs here first.
  List<ServerExtension> get toInstall => extensions?.toInstall ?? const [];

  int get matched => match.links.length;
  int get onlyLocal => match.onlyLocal.length;
  int get onlyRemote => match.onlyRemote.length;

  /// Only on this iPhone, but the server has the extension to add them.
  int get sendable =>
      match.onlyLocal.where((entry) => entry.$2.sendable).length;

  /// Only on this iPhone and can't go to the server: imports, Kuchie repo
  /// sources, or extensions the server lacks.
  int get unsendable => onlyLocal - sendable;

  /// Leave the iPhone library when the server's replaces it. Imports and
  /// Kuchie repo series never do.
  int get replaceable => match.onlyLocal
      .where((entry) => entry.$2 is Sendable || entry.$2 is ExtensionMissing)
      .length;

  /// Only on the server, and this iPhone has the extension to read them.
  int get readableHere => match.onlyRemote.where((entry) => entry.$2).length;
  int get notReadableHere => onlyRemote - readableHere;

  ConnectBranch get branch {
    if (localCount == 0) return ConnectBranch.localEmpty;
    if (remoteCount == 0) return ConnectBranch.remoteEmpty;
    if (onlyLocal == 0 && onlyRemote == 0) return ConnectBranch.allMatched;
    return ConnectBranch.differs;
  }

  /// What the first sync does without asking, for the other branches.
  ConnectChoice? get impliedChoice => switch (branch) {
    ConnectBranch.localEmpty => ConnectChoice.useServer,
    ConnectBranch.remoteEmpty => ConnectChoice.useLocal,
    ConnectBranch.allMatched => ConnectChoice.merge,
    ConnectBranch.differs => null,
  };
}

ConnectAnalysis analyzeConnection({
  required String serverAddress,
  required List<LocalSeriesRef> local,
  required ServerLibrary server,
  required Set<String> localSourceIds,
  ExtensionSuggestions? extensions,
}) => ConnectAnalysis(
  serverAddress: serverAddress,
  extensions: extensions,
  localCount: local.length,
  remoteCount: server.series.length,
  match: matchSeries(
    local: local,
    remote: server.series,
    serverPackages: server.packages,
    localSourceIds: localSourceIds,
  ),
);

/// The server could not be read while analysing.
class ConnectFailure implements Exception {
  const ConnectFailure(this.reachability);

  final SuwayomiReachability reachability;

  bool get signInNeeded => reachability is SuwayomiAuthFailed;

  /// Another server is still connected; it has to be let go first.
  bool get anotherServer => reachability is SuwayomiIdentityChanged;
}

/// Reads both libraries and pairs them. Writes nothing.
final connectAnalysisProvider = FutureProvider.autoDispose<ConnectAnalysis>(
  // The page shows what went wrong at once, with Try again.
  retry: (_, _) => null,
  (ref) async {
    final reachability = await ref.read(suwayomiReachabilityProvider).probe();
    if (reachability is! SuwayomiReachable) throw ConnectFailure(reachability);
    final client = ref
        .read(suwayomiSyncClientProvider)
        .at(reachability.baseUrl);
    final services = await ref.read(localCollectionServicesProvider.future);
    final (server, library, sources) = await (
      readServerLibrary(client),
      services.catalog.list(),
      services.sources.sources(),
    ).wait;
    ExtensionSuggestions? extensions;
    try {
      extensions = await ref
          .read(extensionSyncProvider)
          .suggestionsFrom(SuwayomiBackend(client));
    } catch (_) {
      // The report still shows; extensions can be installed from the Sync page.
    }
    return analyzeConnection(
      serverAddress: reachability.baseUrl,
      local: [
        for (final series in library)
          if (series.inLibrary)
            LocalSeriesRef(
              id: series.id,
              title: series.title,
              sourceId: series.source?.sourceId,
              mangaId: series.source?.mangaId,
              locator: series.source?.locator,
            ),
      ],
      server: server,
      localSourceIds: {
        for (final source in sources) ?suwayomiSourceIdOf(source.id),
      },
      extensions: extensions,
    );
  },
);
