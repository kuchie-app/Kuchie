// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

// Trim past maxBytes to keepBytes on a line boundary; normal writes only append.
const int _maxBytes = 256 * 1024;
const int _keepBytes = 128 * 1024;

/// Prepare a path for synchronous error handlers; null on failure, never blocks startup.
Future<String?> initCrashLog() async {
  try {
    final dir = await getApplicationSupportDirectory();
    final logDir = Directory('${dir.path}/logs');
    logDir.createSync(recursive: true);
    final path = '${logDir.path}/crash.log';
    _trimIfOversized(File(path));
    return path;
  } catch (_) {
    return null;
  }
}

/// No-op on missing path or write failure; crash reporting must never throw.
void writeCrashLog(String? path, String content) {
  if (path == null) return;
  try {
    final file = File(path);
    file.writeAsStringSync(
      '${_takeQueued(path)}$content',
      mode: FileMode.append,
      flush: true,
    );
    _trimIfOversized(file);
  } catch (_) {}
}

/// Lines [queueCrashLog] has yet to write, by path.
final _queued = <String, StringBuffer>{};
final _writing = <String>{};

String _takeQueued(String path) => '${_queued.remove(path) ?? ''}';

/// Appends [content] soon, without holding up the isolate it is called on:
/// waiting for the disk line by line dropped frames while scrolling. A crash
/// goes through [writeCrashLog], which writes what still waits here first.
void queueCrashLog(String? path, String content) {
  if (path == null) return;
  (_queued[path] ??= StringBuffer()).write(content);
  if (_writing.add(path)) unawaited(Future(() => _writeQueued(path)));
}

Future<void> _writeQueued(String path) async {
  try {
    final file = File(path);
    while (_queued.containsKey(path)) {
      await file.writeAsString(_takeQueued(path), mode: FileMode.append);
      if (await file.length() > _maxBytes) _trimIfOversized(file);
    }
  } catch (_) {
    // A log that can't be written must not grow in memory.
    _queued.remove(path);
  } finally {
    _writing.remove(path);
  }
}

/// Trim at maxBytes to the last keepBytes on a line boundary; never throws.
void _trimIfOversized(File file) {
  try {
    if (!file.existsSync() || file.lengthSync() <= _maxBytes) return;
    final bytes = file.readAsBytesSync();
    var start = bytes.length - _keepBytes;
    final nl = bytes.indexOf(0x0A, start); // '\n'
    if (nl != -1 && nl + 1 < bytes.length) start = nl + 1;
    file.writeAsBytesSync(bytes.sublist(start), flush: true);
  } catch (_) {}
}

/// Read the crash log; null when missing or empty.
String? readCrashLog(String? path) {
  if (path == null) return null;
  if (_queued.containsKey(path)) writeCrashLog(path, '');
  try {
    final file = File(path);
    if (!file.existsSync()) return null;
    final content = file.readAsStringSync();
    return content.isEmpty ? null : content;
  } catch (_) {
    return null;
  }
}

/// Delete the log; no-op for a missing path/file and never throws.
void clearCrashLog(String? path) {
  if (path == null) return;
  _queued.remove(path);
  try {
    final file = File(path);
    if (file.existsSync()) file.deleteSync();
  } catch (_) {}
}
