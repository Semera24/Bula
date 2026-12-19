// SPIKE tool: TCP proxy that can simulate a network outage.
//   dart run bin/cutproxy.dart --listen 18444 --target 18443 --cuts 3000:4000,9000:4000
// Each cut "start_ms:length_ms" (from proxy start) destroys every open
// connection and refuses new ones for length_ms.
import 'dart:async';
import 'dart:io';

Future<void> main(List<String> args) async {
  String? opt(String n) {
    final i = args.indexOf('--$n');
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  final listen = int.parse(opt('listen') ?? '18444');
  final target = int.parse(opt('target') ?? '18443');
  final cuts = [
    for (final c in (opt('cuts') ?? '').split(',').where((c) => c.isNotEmpty))
      (int.parse(c.split(':')[0]), int.parse(c.split(':')[1])),
  ];
  var down = false;
  final open = <Socket>{};
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, listen);
  stdout.writeln('proxy 127.0.0.1:$listen -> 127.0.0.1:$target');
  for (final (at, len) in cuts) {
    Timer(Duration(milliseconds: at), () {
      down = true;
      stdout.writeln(
        'CUT ${DateTime.now().toIso8601String()} '
        '(${open.length} connections destroyed)',
      );
      for (final s in open.toList()) {
        s.destroy();
      }
      open.clear();
      Timer(Duration(milliseconds: len), () {
        down = false;
        stdout.writeln('RESTORED ${DateTime.now().toIso8601String()}');
      });
    });
  }
  final lastEnd = cuts.isEmpty
      ? 0
      : cuts.map((c) => c.$1 + c.$2).reduce((a, b) => a > b ? a : b);
  Timer(Duration(milliseconds: lastEnd + 120000), () => exit(0));
  await for (final client in server) {
    if (down) {
      client.destroy();
      continue;
    }
    try {
      final up = await Socket.connect(InternetAddress.loopbackIPv4, target);
      open
        ..add(client)
        ..add(up);
      client.listen(
        up.add,
        onDone: () {
          up.destroy();
        },
        onError: (_) => up.destroy(),
      );
      up.listen(
        client.add,
        onDone: () {
          client.destroy();
        },
        onError: (_) => client.destroy(),
      );
    } on SocketException {
      client.destroy();
    }
  }
}
