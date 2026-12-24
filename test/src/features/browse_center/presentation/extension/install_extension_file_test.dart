// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gql/ast.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:kuchie/src/features/account/data/account_providers.dart';
import 'package:kuchie/src/features/auth/data/auth_credentials_store.dart';
import 'package:kuchie/src/features/browse_center/data/extension_repository/extension_repository.dart';
import 'package:kuchie/src/features/browse_center/presentation/extension/widgets/install_extension_file.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/local_collection/data/local_sources.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/misc/toast/toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../../helpers/fake_extension_repository.dart';
import '../../../../../helpers/legacy_account_access.dart';
import '../../../../../helpers/picked_file.dart';

class _ApkPicker extends FilePickerPlatform {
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
  }) async => PickedTestFile(File('/a.apk'));
}

class _Refusing extends FakeExtensionRepository {
  _Refusing(this.error);

  final Object error;

  @override
  Future<void> installExtensionFile(
    BuildContext context, {
    PlatformFile? file,
  }) async => throw error;
}

class _Credentials extends AuthCredentialsStore {
  @override
  Future<AuthCredentialsState> build() async =>
      const AuthCredentialsState.empty();
}

class _Context extends Fake implements BuildContext {}

void main() {
  Future<String> toastFor(
    WidgetTester tester,
    Object error, {
    required bool local,
  }) async {
    final previous = FilePickerPlatform.instance;
    FilePickerPlatform.instance = _ApkPicker();
    addTearDown(() => FilePickerPlatform.instance = previous);
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    late VoidCallback pick;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => ProviderScope(
              overrides: [
                toastProvider.overrideWithValue(Toast(context)),
                sharedPreferencesProvider.overrideWithValue(preferences),
                settledAccountAccessProvider.overrideWithValue(
                  legacyAccountAccess,
                ),
                authCredentialsStoreProvider.overrideWith(_Credentials.new),
                localLibraryActiveProvider.overrideWithValue(local),
                extensionRepositoryProvider.overrideWithValue(_Refusing(error)),
              ],
              child: Consumer(
                builder: (context, ref, _) {
                  pick = installExtensionAction(context, ref).menu
                      .singleWhere(
                        (item) => item.id == 'install-extension-file',
                      )
                      .onSelected!;
                  return const SizedBox();
                },
              ),
            ),
          ),
        ),
      ),
    );
    pick();
    await tester.pumpAndSettle();
    final text = tester
        .widgetList<ToastWidget>(find.byType(ToastWidget))
        .lastWhere((toast) => toast.isError)
        .text;
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    return text;
  }

  testWidgets('Local mode says in short why a file was refused', (
    tester,
  ) async {
    expect(
      await toastFor(
        tester,
        const LocalSourceSecurityException('The APK contents were modified.'),
        local: true,
      ),
      'This extension failed a security check and was not installed.',
    );
    expect(
      await toastFor(
        tester,
        const FormatException('This APK is not a supported extension.'),
        local: true,
      ),
      'This file or repository is invalid or unsupported.',
    );
  });

  testWidgets('Server mode shows the server\'s own error', (tester) async {
    expect(
      await toastFor(tester, 'Refused by the server', local: false),
      'Refused by the server',
    );
  });

  test('Server mode sends the file to the server', () async {
    final root = await Directory.systemTemp.createTemp('kuchie-apk-upload-');
    addTearDown(() => root.delete(recursive: true));
    final apk = await File('${root.path}/a.apk').writeAsBytes([1, 2, 3]);
    final requests = <Request>[];
    final container = ProviderContainer(
      overrides: [
        localLibraryActiveProvider.overrideWithValue(false),
        settledAccountAccessProvider.overrideWithValue(legacyAccountAccess),
        graphQlClientProvider.overrideWithValue(
          GraphQLClient(
            cache: GraphQLCache(),
            link: Link.function((request, [forward]) async* {
              requests.add(request);
              yield const Response(
                data: {
                  '__typename': 'Mutation',
                  'installExternalExtension': null,
                },
                response: {},
              );
            }),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    await container
        .read(extensionRepositoryProvider)
        .installExtensionFile(_Context(), file: PickedTestFile(apk));

    final request = requests.single;
    expect(
      request.operation.document.definitions
          .whereType<OperationDefinitionNode>()
          .single
          .name!
          .value,
      'InstallExternalExtension',
    );
    final upload = request.variables['extensionFile'] as http.MultipartFile;
    expect(upload.filename, 'a.apk');
    expect(upload.length, 3);
  });
}
