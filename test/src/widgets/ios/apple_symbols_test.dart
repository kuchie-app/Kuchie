import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/widgets/ios/apple_symbols.dart';

/// An icon that is not listed holds the page up where it first shows.
void main() {
  final sources = [
    for (final file in Directory('lib').listSync(recursive: true))
      if (file is File &&
          file.path.endsWith('.dart') &&
          !file.path.endsWith('apple_symbols.dart'))
        file.readAsStringSync(),
  ];

  test('every icon of a glass button is listed', () {
    // The words after "symbol:", up to the next argument.
    final arguments = RegExp(r'\b[sS]ymbol:\s*([^;{}]*?)(?:,\s*\n|\)|$)');
    final names = {
      for (final source in sources)
        for (final match in arguments.allMatches(source))
          for (final name in RegExp("'([a-z0-9.+]+)'").allMatches(match[1]!))
            name[1]!,
    };
    expect(names, contains('ellipsis'));
    expect(
      names.where((name) => !name.contains('+')).toSet(),
      everyElement(isIn(appleSymbols)),
    );
  });

  test('none is listed twice, or without use', () {
    expect(appleSymbols.toSet(), hasLength(appleSymbols.length));
    expect([
      for (final symbol in appleSymbols)
        if (!sources.any((source) => source.contains("'$symbol'"))) symbol,
    ], isEmpty);
  });
}
