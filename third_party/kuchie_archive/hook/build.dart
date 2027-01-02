// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

Future<void> main(List<String> args) => build(args, (input, output) async {
  if (!input.config.buildCodeAssets) return;
  final apple = switch (input.config.code.targetOS) {
    OS.iOS || OS.macOS => true,
    _ => false,
  };
  final root = input.packageRoot.toFilePath();
  final sources = [
    'src/kuchie_archive.c',
    for (final folder in ['src/libarchive', 'src/xz/liblzma'])
      for (final file in Directory('$root$folder').listSync(recursive: true))
        if (file is File && file.path.endsWith('.c'))
          file.path.substring(root.length),
  ]..sort();
  await CBuilder.library(
    name: 'kuchie_archive',
    assetName: 'kuchie_archive.dart',
    sources: sources,
    includes: [
      'src/config',
      'src/libarchive',
      'src/xz/common',
      'src/xz/liblzma/api',
      for (final part in [
        'common',
        'check',
        'lz',
        'rangecoder',
        'lzma',
        'delta',
        'simple',
      ])
        'src/xz/liblzma/$part',
    ],
    defines: {
      'HAVE_CONFIG_H': null,
      '__LIBARCHIVE_BUILD': '1',
      'LZMA_API_STATIC': null,
    },
    // Only this package's own calls leave the library, so nothing in it can
    // meet the system's libarchive, and unused code is dropped.
    flags: [
      '-fvisibility=hidden',
      '-ffunction-sections',
      '-fdata-sections',
      if (apple) ...[
        '-Wl,-dead_strip',
        '-headerpad_max_install_names',
        '-install_name',
        '@rpath/libkuchie_archive.dylib',
      ] else
        '-Wl,--gc-sections',
    ],
    libraries: ['z'],
    optimizationLevel: OptimizationLevel.o2,
  ).run(input: input, output: output);
});
