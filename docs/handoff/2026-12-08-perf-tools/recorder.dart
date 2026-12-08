// Records Flutter.Frame + Kuchie.Route events and Dart memory from a VM service.
// Usage: dart recorder.dart <ws://.../ws> <out.jsonl>
// Stops when <out.jsonl>.stop exists.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  final ws = await WebSocket.connect(args[0]);
  final out = File(args[1]).openWrite(mode: FileMode.append);
  final stopFile = File('${args[1]}.stop');
  final samples = File('${args[1]}.cpu').openWrite(mode: FileMode.append);
  int? lastStart;
  Object? isolateIdRef;
  var nextId = 0;
  final pending = <String, Completer<Map<String, dynamic>>>{};

  Future<Map<String, dynamic>> call(String method, [Map<String, dynamic>? params]) {
    final id = '${nextId++}';
    final c = Completer<Map<String, dynamic>>();
    pending[id] = c;
    ws.add(jsonEncode({'jsonrpc': '2.0', 'id': id, 'method': method, 'params': params ?? {}}));
    return c.future;
  }

  void log(Map<String, Object?> m) {
    m['wall'] = DateTime.now().microsecondsSinceEpoch;
    out.writeln(jsonEncode(m));
  }

  ws.listen((raw) {
    final msg = jsonDecode(raw as String) as Map<String, dynamic>;
    if (msg.containsKey('id')) {
      pending.remove(msg['id'])?.complete(msg);
      return;
    }
    if (msg['method'] == 'streamNotify') {
      final event = msg['params']['event'] as Map<String, dynamic>;
      if (event['kind'] == 'Extension') {
        final kind = event['extensionKind'];
        final data = event['extensionData'] as Map<String, dynamic>;
        if (kind == 'Flutter.Frame') {
          log({'type': 'frame', ...data});
          final el = (data['elapsed'] as num).toInt();
          final st = (data['startTime'] as num).toInt();
          final gap = lastStart == null ? 0 : st - lastStart!;
          lastStart = st;
          // Slow frame, or a long gap (main thread blocked) inside an active burst.
          if (Platform.environment['KUCHIE_CPU'] == '1' && (el > 30000 || (gap > 40000 && gap < 400000))) {
            final from = el > 30000 ? st - 50000 : st - gap;
            final extent = el > 30000 ? el + 100000 : gap + 20000;
            Future<void>.delayed(const Duration(milliseconds: 800), () async {
              final r = await call('getCpuSamples', {
                'isolateId': isolateIdRef,
                'timeOriginMicros': from,
                'timeExtentMicros': extent,
              });
              samples.writeln(jsonEncode({'frameStart': st, 'elapsed': el, 'gap': gap, 'resp': r['result']}));
            });
          }
        } else if (kind == 'Kuchie.Route') {
          log({'type': 'route', 'loc': data['loc']});
          stdout.writeln('route ${data['loc']}');
        }
      } else if (event['kind'] == 'GC') {
        log({'type': 'gc'});
      }
    }
  }, onDone: () => stdout.writeln('socket closed'));

  final vm = await call('getVM');
  final isolates = (vm['result']['isolates'] as List).cast<Map<String, dynamic>>();
  final main = isolates.firstWhere((i) => i['name'].toString().contains('main'),
      orElse: () => isolates.first);
  final isolateId = main['id'];
  isolateIdRef = isolateId;
  await call('streamListen', {'streamId': 'Extension'});
  await call('streamListen', {'streamId': 'GC'});
  stdout.writeln('recording isolate $isolateId');

  while (!stopFile.existsSync()) {
    await Future<void>.delayed(const Duration(seconds: 1));
    try {
      final mem = await call('getMemoryUsage', {'isolateId': isolateId});
      final r = mem['result'] as Map<String, dynamic>?;
      if (r != null) {
        log({'type': 'mem', 'heap': r['heapUsage'], 'cap': r['heapCapacity'], 'ext': r['externalUsage']});
      }
    } catch (_) {}
  }
  await Future<void>.delayed(const Duration(seconds: 2));
  await samples.flush();
  await samples.close();
  await out.flush();
  await out.close();
  await ws.close();
  exit(0);
}
