import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../../constants/enum.dart';
import '../../../global_providers/global_providers.dart';
import '../../../utils/network/graphql_errors.dart';
import '../../auth/data/custom_headers_store.dart';
import '../../onboarding/data/server_resolver.dart';
import '../domain/account_access.dart';
import 'account_providers.dart';
import 'graphql/__generated__/account.graphql.dart';

final accountProbeHttpClientProvider = Provider<http.Client Function()>(
  (ref) => http.Client.new,
);

Future<AccountCapability> probeServerAccountCapability(
  String baseUrl, {
  http.Client? client,
  Map<String, String>? headers,
}) async {
  if (baseUrl.isEmpty) return AccountCapability.unknown;
  final owned = client ?? http.Client();
  try {
    final gql = GraphQLClient(
      link: HttpLink(
        graphqlUriFor(baseUrl).toString(),
        httpClient: owned,
        httpResponseDecoder: kuchieHttpResponseDecoder,
        defaultHeaders: headers ?? const {},
      ),
      cache: GraphQLCache(store: InMemoryStore()),
    );
    final result = await gql
        .query$AccountCapability(
          Options$Query$AccountCapability(fetchPolicy: FetchPolicy.noCache),
        )
        .timeout(const Duration(seconds: 10));
    return classifyAccountResponse(result);
  } on Object {
    return AccountCapability.unknown;
  } finally {
    if (client == null) owned.close();
  }
}

AccountCapability useServerAccountCapability(
  WidgetRef ref,
  String baseUrl,
  AuthType authType,
) {
  final capability = useState(AccountCapability.unknown);
  useEffect(() {
    capability.value = AccountCapability.unknown;
    if (authType != AuthType.uiLogin || baseUrl.isEmpty) return null;
    var alive = true;
    () async {
      final probeClient = ref.read(accountProbeHttpClientProvider)();
      try {
        final probed = await probeServerAccountCapability(
          baseUrl,
          client: probeClient,
          headers: ref.read(customHttpHeadersProvider).value,
        );
        if (alive) capability.value = probed;
      } finally {
        probeClient.close();
      }
    }();
    return () {
      alive = false;
    };
  }, [baseUrl, authType]);
  return capability.value;
}

/// Whether the server at [baseUrl] may take codes for a new account or a new
/// password.
bool useAccountCodesOffered(WidgetRef ref, String baseUrl, AuthType authType) {
  final probed = useServerAccountCapability(ref, baseUrl, authType);
  return authType == AuthType.uiLogin &&
      (ref.watch(authTypeKeyProvider) != AuthType.uiLogin ||
          ref.watch(settledAccountAccessProvider).capability !=
              AccountCapability.unsupported) &&
      probed != AccountCapability.unsupported;
}
