import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';

void main() {
  test('kept covers must be images, not error pages', () {
    expect(looksLikeImage(const [0xFF, 0xD8, 0xFF, 0xE0]), isTrue);
    expect(looksLikeImage(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A]), isTrue);
    expect(looksLikeImage(utf8.encode('GIF89a')), isTrue);
    expect(looksLikeImage(utf8.encode('RIFF\x00\x00\x00\x00WEBPVP8 ')), isTrue);
    expect(looksLikeImage(utf8.encode('\x00\x00\x00\x1cftypavif')), isTrue);
    expect(looksLikeImage(utf8.encode('<!DOCTYPE html><html>')), isFalse);
    expect(looksLikeImage(utf8.encode('{"error":"forbidden"}')), isFalse);
    expect(looksLikeImage(const []), isFalse);
  });
}
