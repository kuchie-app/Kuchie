import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:http/http.dart' show MultipartFile;
import 'package:kuchie/src/features/settings/data/backup/backup_settings_repository.dart';

import '../../../../helpers/legacy_account_access.dart';

class _Answer extends Link {
  @override
  Stream<Response> request(Request request, [NextLink? forward]) async* {
    yield const Response(
      response: {},
      data: {
        '__typename': 'Query',
        'validateBackup': {
          '__typename': 'ValidateBackupResult',
          'missingSources': [
            {'__typename': 'ValidateBackupSource', 'id': '1', 'name': 'One'},
            {'__typename': 'ValidateBackupSource', 'id': '22', 'name': ''},
            {'__typename': 'ValidateBackupSource', 'id': '333', 'name': ''},
          ],
        },
      },
    );
  }
}

void main() {
  test('a missing source without a name is told apart by its id', () async {
    final repo = BackupSettingsRepository(
      GraphQLClient(link: _Answer(), cache: GraphQLCache()),
      permissions: legacyAccountPermissions,
    );
    expect(await repo.validateBackup(MultipartFile.fromBytes('backup', [1])), {
      'One',
      'Source 22',
      'Source 333',
    });
  });
}
