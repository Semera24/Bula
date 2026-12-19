// Desktop load client for the spike.
//   dart run bin/load.dart --url https://127.0.0.1:18443 --secret <s>
//     [--pin <sha256>] [--orders 250] [--device dev-desktop] [--wait-health]
//     [--workers 4] [--pace-ms N]   (soak: --workers 1 --pace-ms 5000)
import 'dart:convert';
import 'dart:io';

import 'package:hub_core/hub_core.dart';

Future<void> main(List<String> args) async {
  String? opt(String name) {
    final i = args.indexOf('--$name');
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  final secret = opt('secret');
  final url = opt('url');
  if (secret == null || url == null) {
    stderr.writeln('--url and --secret are required');
    exitCode = 64;
    return;
  }
  final device = opt('device') ?? 'dev-desktop';
  final client = LanClient(
    baseUri: Uri.parse(url),
    deviceToken: spikeToken(secret, device),
    pinSha256: opt('pin'),
  );
  if (args.contains('--wait-health')) {
    final t = await waitForHealth(client);
    stdout.writeln(jsonEncode({'health_after_ms': t?.inMilliseconds}));
    client.close();
    return;
  }
  final runId = opt('run') ?? 'r${DateTime.now().millisecondsSinceEpoch}';
  final report = await runSpikeLoad(
    client,
    deviceId: device,
    runId: runId,
    orders: int.parse(opt('orders') ?? '250'),
    workers: int.parse(opt('workers') ?? '4'),
    pace: opt('pace-ms') == null
        ? null
        : Duration(milliseconds: int.parse(opt('pace-ms')!)),
    log: stdout.writeln,
  );
  stdout.writeln(
    const JsonEncoder.withIndent('  ')
        .convert({'run_id': runId, 'url': url, ...report.toJson()}),
  );
  client.close();
  exitCode = report.passed ? 0 : 1;
}
