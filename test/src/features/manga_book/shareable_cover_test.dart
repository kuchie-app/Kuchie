import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_thumbnail_viewer/cover_viewer.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _Paths extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  _Paths(this.folder);

  final String folder;

  @override
  Future<String?> getTemporaryPath() async => folder;
}

void main() {
  test('a kept Local cover is shared under its image type', () async {
    final folder = await Directory.systemTemp.createTemp('cover');
    addTearDown(() => folder.delete(recursive: true));
    PathProviderPlatform.instance = _Paths(folder.path);

    final png = [0x89, 0x50, 0x4E, 0x47, for (var i = 0; i < 12; i++) 0];
    final kept = await File(p.join(folder.path, 'a.img')).writeAsBytes(png);
    final shared = await shareableCover(kept);
    expect(p.extension(shared.path), '.png');
    expect(await shared.readAsBytes(), png);

    final custom = File(p.join(folder.path, 'b.jpg'));
    expect(await shareableCover(custom), same(custom));
  });
}
