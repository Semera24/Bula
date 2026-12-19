// Desktop hub (fallback-host check). SPIKE: dev tokens from --secret.
//   dart run bin/hub.dart --dir <data dir> --secret <s> [--port 8443]
//     [--bind 127.0.0.1] [--cert c.pem --key k.pem]
import 'dart:io';

import 'package:hub_core/hub_core.dart';

Future<void> main(List<String> args) async {
  String? opt(String name) {
    final i = args.indexOf('--$name');
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  final dir = opt('dir') ?? 'hub_data';
  final secret = opt('secret');
  if (secret == null) {
    stderr.writeln('--secret is required');
    exitCode = 64;
    return;
  }
  final hub = Hub.open(
    journalPath: '$dir/journal.jsonl',
    hubId: spikeHubId,
    tenantId: spikeTenant,
    branchId: spikeBranch,
    devices: spikeDevices(secret),
    actors: spikeActors,
  );
  final cert = opt('cert');
  final key = opt('key');
  final tls = cert != null && key != null
      ? (SecurityContext()
          ..useCertificateChain(cert)
          ..usePrivateKey(key))
      : null;
  final server = await LanServer.start(
    hub,
    address: opt('bind') ?? '127.0.0.1',
    port: int.parse(opt('port') ?? '8443'),
    tls: tls,
    selfCheckPin: cert == null
        ? null
        : pinFromPem(File(cert).readAsStringSync()),
  );
  stdout.writeln(
    'hub ${hub.hubId} gen ${hub.writerGeneration} seq ${hub.seq} '
    'boot ${hub.bootCount} ready ${server.ready} on ${tls == null ? 'http' : 'https'}://'
    '${opt('bind') ?? '127.0.0.1'}:${server.port}',
  );
}
