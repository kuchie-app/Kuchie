import 'dart:io';

import 'package:file_picker/file_picker.dart';

/// A file on disk as the picker returns it.
final class PickedTestFile extends PlatformFile {
  PickedTestFile(File file) : uri = file.uri;

  @override
  final Uri uri;

  @override
  String get name => uri.pathSegments.last;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
