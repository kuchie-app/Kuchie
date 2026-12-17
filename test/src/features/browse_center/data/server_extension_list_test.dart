import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gql/ast.dart';
import 'package:graphql/client.dart';
import 'package:kuchie/src/features/browse_center/data/extension_repository/extension_repository.dart';

import '../../../../helpers/legacy_account_access.dart';

Map<String, dynamic> _extension(String pkgName) => {
  '__typename': 'ExtensionType',
  'apkName': null,
  'hasUpdate': false,
  'iconUrl': '',
  'isInstalled': false,
  'contentWarning': 'SAFE',
  'isObsolete': false,
  'lang': 'en',
  'name': pkgName,
  'pkgName': pkgName,
  'versionCodeLong': '1',
  'versionName': '1.0',
  'storeIndexUrl': null,
  'extensionLib': null,
  'extensionStore': null,
};

/// A server with a saved extension list; asking its stores waits for
/// [stores] when set.
class _Server {
  final calls = <String>[];
  var saved = <Map<String, dynamic>>[];
  Completer<List<Map<String, dynamic>>>? stores;

  late final client = GraphQLClient(
    cache: GraphQLCache(),
    link: Link.function((request, [forward]) async* {
      final name = request.operation.document.definitions
          .whereType<OperationDefinitionNode>()
          .single
          .name!
          .value;
      calls.add(name);
      if (name == 'FetchExtensionListStore') {
        saved = await (stores?.future ?? Future.value(saved));
        yield Response(
          data: {
            '__typename': 'Mutation',
            'fetchExtensions': {
              '__typename': 'FetchExtensionsPayload',
              'clientMutationId': null,
              'extensions': saved,
            },
          },
          response: const {},
        );
      } else {
        yield Response(
          data: {
            '__typename': 'Query',
            'extensions': {'__typename': 'ExtensionNodeList', 'nodes': saved},
          },
          response: const {},
        );
      }
    }),
  );

  ExtensionRepository repository() =>
      ExtensionRepository(client, permissions: legacyAccountPermissions);
}

List<String> _names(List<dynamic>? list) => [
  for (final extension in list ?? const []) extension.pkgName as String,
];

void main() {
  test('the saved list shows while the stores are asked behind it', () async {
    final server = _Server()..saved = [_extension('a')];
    server.stores = Completer();
    final repository = server.repository();
    final refreshed = repository.storesRefreshed.first;

    expect(_names(await repository.getExtensionListStream()), ['a']);
    await pumpEventQueue();
    expect(server.calls, [
      'SavedExtensionListStore',
      'FetchExtensionListStore',
    ]);

    server.stores!.complete([_extension('a'), _extension('b')]);
    await refreshed;
    // The stores' answer is saved; the next list reads it without asking.
    expect(_names(await repository.getExtensionListStream()), ['a', 'b']);
    expect(
      server.calls.where((c) => c == 'FetchExtensionListStore'),
      hasLength(1),
    );
  });

  test('waits for the stores when nothing is saved yet', () async {
    final server = _Server()..stores = Completer();
    final list = server.repository().getExtensionListStream();
    var done = false;
    unawaited(list.then((_) => done = true));
    await pumpEventQueue();
    expect(done, isFalse);

    server.stores!.complete([_extension('a')]);
    expect(_names(await list), ['a']);
  });

  test('a pull to refresh waits for the stores', () async {
    final server = _Server()..saved = [_extension('a')];
    final repository = server.repository();
    await repository.getExtensionListStream();
    await pumpEventQueue();

    server.stores = Completer();
    server.calls.clear();
    repository.forgetStoreRefresh();
    final list = repository.getExtensionListStream();
    var done = false;
    unawaited(list.then((_) => done = true));
    await pumpEventQueue();
    expect(done, isFalse);
    expect(server.calls, ['FetchExtensionListStore']);

    server.stores!.complete([_extension('a'), _extension('b')]);
    expect(_names(await list), ['a', 'b']);
  });
}
