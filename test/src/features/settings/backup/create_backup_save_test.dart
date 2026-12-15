import 'dart:io';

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

  BackupFlags? created;
  BackupFlags? restored;

  @override
  Future<String?> createBackup(BackupFlags flags) async {
    created = flags;
    return '/api/graphql/files/backup/server_2026.tachibk';
  }

  @override
  Future<Set<String>?> validateBackup(http.MultipartFile file) async => {};

  @override
  Future<String?> restoreBackup(
    http.MultipartFile file,
    BackupFlags flags,
  ) async {
    restored = flags;
    return null;
  }
}

class _Basic extends Credentials {
  @override
  Future<String?> build() async => 'Basic qa';
}

class _NoSession extends AuthCredentialsStore {
  @override
  Future<AuthCredentialsState> build() async => const AuthCredentialsState();
}

final class _PickedFile extends PlatformFile {
  _PickedFile(this.uri);

  @override
  final Uri uri;

  @override
  String get name => uri.pathSegments.last;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SavePicker extends FilePickerPlatform {
  _SavePicker(this.picked);

  final File picked;
  final saved = <(String, List<int>)>[];

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    void Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => _PickedFile(picked.uri);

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

// Mihon files carry no settings, so none may be made or restored.
void _expectLibraryOnly(BackupFlags? flags) {
  expect(flags!.includeManga, isTrue);
  expect(flags.includeCategories, isTrue);
  expect(flags.includeChapters, isTrue);
  expect(flags.includeHistory, isTrue);
  expect(flags.includeTracking, isTrue);
  expect(flags.includeClientData, isFalse);
  expect(flags.includeServerSettings, isFalse);
  expect(flags.includeUserSettings, isFalse);
}

void main() {
  late Directory folder;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('kuchie_backup_test');
    File('${folder.path}/mihon.tachibk').writeAsBytesSync([1]);
  });
  tearDown(() => folder.deleteSync(recursive: true));

  late _Repo repo;
  late _SavePicker picker;
  late http.Request? asked;
  late ToastWidget? toast;

  /// Opens the section, taps [row], then [confirm] if given.
  Future<void> tapRow(
    WidgetTester tester,
    String row, {
    String? confirm,
    int status = 200,
  }) async {
    repo = _Repo();
    picker = _SavePicker(File('${folder.path}/mihon.tachibk'));
    asked = null;
    final previous = FilePickerPlatform.instance;
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = previous);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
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
                return repo;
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
        // The row's ring turns while it works, so nothing settles; the picked
        // file is read for real.
        Future<void> wait() async {
          for (var i = 0; i < 10; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 5)),
            );
            await tester.pump(const Duration(milliseconds: 50));
          }
        }

        await tester.tap(find.text(row));
        await wait();
        if (confirm != null) {
          await tester.tap(find.text(confirm));
          await wait();
        }
        toast = find.byType(ToastWidget).evaluate().isEmpty
            ? null
            : tester.widget<ToastWidget>(find.byType(ToastWidget).last);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      },
      () => MockClient((request) async {
        asked = request;
        return http.Response.bytes([1, 2, 3], status);
      }),
    );
  }

  testWidgets('a Mihon backup holds the library and is fetched signed in', (
    tester,
  ) async {
    await tapRow(tester, 'Create Mihon backup');
    _expectLibraryOnly(repo.created);
    expect(asked!.url.path, '/api/graphql/files/backup/server_2026.tachibk');
    expect(asked!.headers['Authorization'], 'Basic qa');
    expect(picker.saved.single.$1, 'server_2026.tachibk');
    expect(picker.saved.single.$2, [1, 2, 3]);
    expect(toast!.isError, isFalse);
  });

  testWidgets("the server's own backup asks what to include", (tester) async {
    await tapRow(tester, 'Create backup', confirm: 'OK');
    expect(repo.created!.includeServerSettings, isTrue);
    expect(repo.created!.includeClientData, isTrue);
    expect(picker.saved, hasLength(1));
  });

  testWidgets('a refused download saves nothing and says so', (tester) async {
    await tapRow(tester, 'Create Mihon backup', status: 401);
    expect(picker.saved, isEmpty);
    expect(toast!.isError, isTrue);
  });

  testWidgets('a Mihon import asks first and leaves settings alone', (
    tester,
  ) async {
    await tapRow(tester, 'Import Mihon backup', confirm: 'Cancel');
    expect(repo.restored, isNull);
    await tapRow(tester, 'Import Mihon backup', confirm: 'OK');
    _expectLibraryOnly(repo.restored);
  });

  testWidgets("restoring the server's own backup keeps its settings", (
    tester,
  ) async {
    await tapRow(tester, 'Restore backup', confirm: 'OK');
    expect(repo.restored!.includeServerSettings, isTrue);
  });
}
