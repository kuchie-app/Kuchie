// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// QA builds only (`--dart-define=KUCHIE_QA_TRACE=true`): each step of a
/// page's translation is written with its time as one JSON line to
/// `Library/Caches/qa_trace.jsonl`, to measure speed and compare engines.
/// Other builds leave it out.
const qaTrace = bool.fromEnvironment('KUCHIE_QA_TRACE');

String? _path;
Future<void>? _ready;

void qaTraceEvent(String event, Map<String, Object?> data) {
  if (!qaTrace) return;
  final line = jsonEncode({
    'ms': DateTime.now().millisecondsSinceEpoch,
    'event': event,
    ...data,
  });
  _ready ??= getApplicationCacheDirectory().then(
    (directory) => _path = '${directory.path}/qa_trace.jsonl',
    onError: (Object _) => null,
  );
  _ready!.then((_) {
    if (_path case final path?) {
      File(path).writeAsStringSync('$line\n', mode: FileMode.append);
    }
  });
}
