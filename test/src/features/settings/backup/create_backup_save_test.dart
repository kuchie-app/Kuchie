import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuchie/src/constants/enum.dart';
import 'package:kuchie/src/features/auth/data/auth_credentials_store.dart';
import 'package:kuchie/src/features/settings/data/backup/backup_settings_repository.dart';
import 'package:kuchie/src/features/settings/data/server_connection/basic_auth_credentials.dart';
import 'package:kuchie/src/features/settings/domain/backup/backup_flags.dart';
import 'package:kuchie/src/features/settings/presentation/backup/widgets/backup_and_restore/backup_and_restore_section.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/misc/toast/toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/legacy_account_access.dart';

class _Repo extends BackupSettingsRepository {
  _Repo()
    : super(
        GraphQLClient(
          link: HttpLink('http://localhost:0'),
          cache: GraphQLCache(),
        ),
        permissions: legacyAccountPermissions,
      );

  @override
  Future<String?> createBackup(BackupFlags flags) async =>
      '/api/graphql/files/backup/server_2026.tachibk';
}

class _Basic extends Credentials {
  @override
  Future<String?> build() async => 'Basic qa';
}

class _NoSession extends AuthCredentialsStore {
  @override
  Future<AuthCredentialsState> build() async => const AuthCredentialsState();
}

class _SavePicker extends FilePickerPlatform {
  final saved = <(String, List<int>)>[];

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    String mimeType = 'application/octet-stream',
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileSaving,
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    saved.add((fileName, bytes));
    return Uri.file('/$fileName');
  }
}

void main() {
  Future<(_SavePicker, http.Request, ToastWidget)> create(
    WidgetTester tester,
    http.Response response,
  ) async {
    final picker = _SavePicker();
    final previous = FilePickerPlatform.instance;
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = previous);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    late http.Request asked;
    late ToastWidget toast;
    await http.runWithClient(
      () async {
        late Toast shownBy;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              toastProvider.overrideWith((ref) => shownBy),
              backupSettingsRepositoryProvider.overrideWith((ref) {
                // The real client loads the sign-in before any request.
                ref.watch(credentialsProvider);
                return _Repo();
              }),
              backupUserSettingsProvider.overrideWith((ref) => null),
              authTypeKeyProvider.overrideWithValue(AuthType.basic),
              credentialsProvider.overrideWith(_Basic.new),
              authCredentialsStoreProvider.overrideWith(_NoSession.new),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Builder(
                  builder: (context) {
                    shownBy = Toast(context);
                    return const BackupAndRestoreSection();
                  },
                ),
              ),
            ),
          ),
        );
        // The row's ring turns while it works, so nothing settles.
        Future<void> wait() async {
          for (var i = 0; i < 10; i++) {
            await tester.pump(const Duration(milliseconds: 50));
          }
        }

        await tester.tap(find.text('Create Mihon backup'));
        await wait();
        await tester.tap(find.text('OK'));
        await wait();
        toast = tester.widget<ToastWidget>(find.byType(ToastWidget));
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
      },
      () => MockClient((request) async {
        asked = request;
        return response;
      }),
    );
    return (picker, asked, toast);
  }

  testWidgets('a server backup is fetched signed in, then saved', (
    tester,
  ) async {
    final (picker, asked, toast) = await create(
      tester,
      http.Response.bytes([1, 2, 3], 200),
    );
    expect(asked.url.path, '/api/graphql/files/backup/server_2026.tachibk');
    expect(asked.headers['Authorization'], 'Basic qa');
    expect(picker.saved.single.$1, 'server_2026.tachibk');
    expect(picker.saved.single.$2, [1, 2, 3]);
    expect(toast.isError, isFalse);
  });

  testWidgets('a refused download saves nothing and says so', (tester) async {
    final (picker, _, toast) = await create(
      tester,
      http.Response('Unauthorized', 401),
    );
    expect(picker.saved, isEmpty);
    expect(toast.isError, isTrue);
  });
}
