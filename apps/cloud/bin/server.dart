// Bula cloud API. Settings from environment variables: see CloudConfig.
import 'dart:async';
import 'dart:io';

import 'package:bula_cloud/bula_cloud.dart';
import 'package:postgres/postgres.dart';

Future<void> main() async {
  void log(String line) =>
      stdout.writeln('${DateTime.now().toUtc().toIso8601String()} $line');
  final CloudConfig config;
  try {
    config = CloudConfig.fromEnv(Platform.environment);
  } on ConfigError catch (e) {
    stderr.writeln(e);
    exitCode = 2;
    return;
  }
  final owner = config.owner;
  if (config.migrateOnStart && owner != null) {
    final c = await Connection.open(
      config.endpoint(owner),
      settings: config.connectionSettings,
    );
    try {
      final applied = await migrate(c, apiRole: config.api.user);
      log(
        applied.isEmpty ? 'schema up to date' : 'applied ${applied.join(', ')}',
      );
    } finally {
      await c.close();
    }
  }
  final pool = Pool<Object?>.withEndpoints([
    config.endpoint(config.api),
  ], settings: config.poolSettings());
  await checkSchema(pool);
  final server = CloudServer(pool: pool, config: config, log: log);
  await server.start();
  log('listening on ${config.host}:${server.port}');
  final stop = Completer<void>();
  for (final s in [
    ProcessSignal.sigint,
    if (!Platform.isWindows) ProcessSignal.sigterm,
  ]) {
    unawaited(
      s.watch().first.then((_) {
        if (!stop.isCompleted) stop.complete();
      }),
    );
  }
  await stop.future;
  log('stopping');
  await server.close();
  await pool.close();
}
