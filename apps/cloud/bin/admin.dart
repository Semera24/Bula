// Operator commands, run as the tables' owner (PGUSER/PGPASSWORD) with the
// same environment as the server:
//   dart run bin/admin.dart migrate
//   dart run bin/admin.dart create-cafe <tenant> <name> <branch> <branch name>
//   dart run bin/admin.dart add-owner <tenant> <login> <display name>
//       (password from BULA_NEW_PASSWORD, never on the command line)
//   dart run bin/admin.dart add-operator <login> <display name> [admin|viewer]
//       (password from BULA_NEW_PASSWORD)
//   dart run bin/admin.dart add-hub <tenant> <branch> <hub>
//       (prints the hub token once)
//   dart run bin/admin.dart health
//       (asks this machine's server for /health; exit 0 when ok. Needs no
//       database login: the container health check)
import 'dart:io';

import 'package:bula_cloud/bula_cloud.dart';
import 'package:postgres/postgres.dart';

Future<void> main(List<String> args) async {
  if (args case ['health']) {
    exitCode = await health(Platform.environment);
    return;
  }
  final config = CloudConfig.fromEnv(Platform.environment);
  final login = config.owner;
  if (login == null) {
    stderr.writeln('PGUSER and PGPASSWORD (the tables owner) are needed.');
    exitCode = 2;
    return;
  }
  final c = await Connection.open(
    config.endpoint(login),
    settings: config.connectionSettings,
  );
  try {
    switch (args) {
      case ['migrate']:
        final applied = await migrate(c, apiRole: config.api.user);
        stdout.writeln(
          applied.isEmpty ? 'Up to date.' : 'Applied: ${applied.join(', ')}',
        );
      case ['create-cafe', final t, final name, final b, final bName]:
        await createCafe(
          c,
          tenantId: t,
          name: name,
          branchId: b,
          branchName: bName,
        );
        stdout.writeln('Café $t created with branch $b.');
      case ['add-owner', final t, final l, final name]:
        final pw = Platform.environment['BULA_NEW_PASSWORD'];
        if (pw == null) {
          stderr.writeln('Set BULA_NEW_PASSWORD for the new account.');
          exitCode = 2;
          return;
        }
        final id = await addWebAccount(
          c,
          tenantId: t,
          login: l,
          displayName: name,
          password: pw,
        );
        stdout.writeln('Account $id created.');
      case ['add-operator', final l, final name, ...final rest]
          when rest.length <= 1:
        final pw = Platform.environment['BULA_NEW_PASSWORD'];
        if (pw == null) {
          stderr.writeln('Set BULA_NEW_PASSWORD for the new account.');
          exitCode = 2;
          return;
        }
        final id = await addOperator(
          c,
          login: l,
          displayName: name,
          password: pw,
          role: rest.isEmpty ? 'admin' : rest.single,
        );
        stdout.writeln('Operator $id created.');
      case ['add-hub', final t, final b, final hub]:
        final token = await addHub(c, tenantId: t, branchId: b, hubId: hub);
        stdout.writeln(
          'Hub $hub registered. Its token (shown once, keep it secret):',
        );
        stdout.writeln(token);
      default:
        stderr.writeln(
          'Commands: migrate | create-cafe | add-owner | add-operator | add-hub | health (see the top of bin/admin.dart)',
        );
        exitCode = 64;
    }
  } on ArgumentError catch (e) {
    stderr.writeln(e.message);
    exitCode = 2;
  } finally {
    await c.close();
  }
}

/// 0 when the server on this machine answers `/health` with 200 in time.
Future<int> health(Map<String, String> env) async {
  final port = int.tryParse(env['BULA_PORT'] ?? '') ?? 8080;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
  try {
    final req = await client.getUrl(Uri.parse('http://127.0.0.1:$port/health'));
    final res = await req.close().timeout(const Duration(seconds: 5));
    await res.drain<void>();
    return res.statusCode == 200 ? 0 : 1;
  } on Object {
    return 1;
  } finally {
    client.close(force: true);
  }
}
