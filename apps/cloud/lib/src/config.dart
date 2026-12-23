/// Server settings, from environment variables only (no settings file, so
/// secrets come from the compose file's environment or a secret store).
library;

import 'package:postgres/postgres.dart';

class DbLogin {
  const DbLogin(this.user, this.password);
  final String user;
  final String password;
}

class CloudConfig {
  const CloudConfig({
    required this.host,
    required this.port,
    required this.dbHost,
    required this.dbPort,
    required this.database,
    required this.api,
    this.owner,
    this.dbSsl = false,
    this.secureCookies = true,
    this.publicUrl,
    this.migrateOnStart = true,
    this.trustProxy = false,
    this.production = false,
  });

  /// Address the HTTP server listens on. Default 127.0.0.1: behind Caddy on
  /// the same machine, or in a container with BULA_HOST=0.0.0.0.
  final String host;
  final int port;
  final String dbHost;
  final int dbPort;
  final String database;

  /// The role requests run as: not the tables' owner, no BYPASSRLS.
  final DbLogin api;

  /// The tables' owner, for migrations only. Null: the server does not
  /// migrate and only checks the schema version.
  final DbLogin? owner;
  final bool dbSsl;

  /// Session cookie only over HTTPS. Off only for local tests.
  final bool secureCookies;
  final String? publicUrl;
  final bool migrateOnStart;

  /// Requests come through a reverse proxy on this machine (Caddy), so the
  /// client address is in `X-Forwarded-For`. Only with BULA_HOST bound to
  /// the proxy's network; see http_util.clientAddress.
  final bool trustProxy;

  /// `BULA_PRODUCTION=true`: the server refuses to start with settings that
  /// are only safe on a test machine (see [productionProblems]).
  final bool production;

  /// Variables:
  /// - `BULA_HOST` (127.0.0.1), `BULA_PORT` (8080), `BULA_PUBLIC_URL`
  /// - `PGHOST` (127.0.0.1), `PGPORT` (5432), `PGDATABASE` (bula)
  /// - `BULA_API_USER`, `BULA_API_PASSWORD` (required)
  /// - `PGUSER`, `PGPASSWORD` (owner, optional; needed to migrate)
  /// - `BULA_DB_SSL` (`require` or `disable`, default disable: same host
  ///   or private network)
  /// - `BULA_SECURE_COOKIES` (true), `BULA_MIGRATE_ON_START` (true),
  ///   `BULA_TRUST_PROXY` (false)
  /// - `BULA_PRODUCTION` (false): refuse unsafe settings, see
  ///   [productionProblems]
  factory CloudConfig.fromEnv(Map<String, String> env) {
    String need(String k) {
      final v = env[k];
      if (v == null || v.isEmpty) throw ConfigError('$k is not set');
      return v;
    }

    int number(String k, int fallback) {
      final v = env[k];
      if (v == null || v.isEmpty) return fallback;
      final n = int.tryParse(v);
      if (n == null || n < 1 || n > 65535) {
        throw ConfigError('$k must be a port number');
      }
      return n;
    }

    bool flag(String k, bool fallback) => switch (env[k]?.toLowerCase()) {
      null || '' => fallback,
      'true' || '1' || 'yes' => true,
      'false' || '0' || 'no' => false,
      _ => throw ConfigError('$k must be true or false'),
    };

    final ownerUser = env['PGUSER'];
    final ssl = switch (env['BULA_DB_SSL']?.toLowerCase()) {
      null || '' || 'disable' => false,
      'require' => true,
      _ => throw ConfigError('BULA_DB_SSL must be require or disable'),
    };
    final config = CloudConfig(
      host: env['BULA_HOST']?.isNotEmpty == true
          ? env['BULA_HOST']!
          : '127.0.0.1',
      port: number('BULA_PORT', 8080),
      dbHost: env['PGHOST']?.isNotEmpty == true ? env['PGHOST']! : '127.0.0.1',
      dbPort: number('PGPORT', 5432),
      database: env['PGDATABASE']?.isNotEmpty == true
          ? env['PGDATABASE']!
          : 'bula',
      api: DbLogin(need('BULA_API_USER'), need('BULA_API_PASSWORD')),
      owner: ownerUser == null || ownerUser.isEmpty
          ? null
          : DbLogin(ownerUser, need('PGPASSWORD')),
      dbSsl: ssl,
      secureCookies: flag('BULA_SECURE_COOKIES', true),
      publicUrl: env['BULA_PUBLIC_URL'],
      migrateOnStart: flag('BULA_MIGRATE_ON_START', true),
      trustProxy: flag('BULA_TRUST_PROXY', false),
      production: flag('BULA_PRODUCTION', false),
    );
    if (config.production) {
      final problems = config.productionProblems();
      if (problems.isNotEmpty) {
        throw ConfigError('BULA_PRODUCTION is on, but: ${problems.join('; ')}');
      }
    }
    return config;
  }

  /// Settings that are fine on a test machine but unsafe on the real
  /// server (from Weraje Ale's WERAJE_PRODUCTION). Empty when all is well.
  /// Names only the variable, never a value.
  List<String> productionProblems() => [
    if (!secureCookies) 'BULA_SECURE_COOKIES must be true',
    if (!(publicUrl ?? '').startsWith('https://'))
      'BULA_PUBLIC_URL must start with https://',
    if (api.password.length < 16)
      'BULA_API_PASSWORD must be at least 16 characters',
    if (owner != null && owner!.user == api.user)
      'BULA_API_USER must not be the tables owner (PGUSER)',
    if (!trustProxy)
      'BULA_TRUST_PROXY must be true (the server runs behind Caddy)',
  ];

  Endpoint endpoint(DbLogin login) => Endpoint(
    host: dbHost,
    port: dbPort,
    database: database,
    username: login.user,
    password: login.password,
  );

  ConnectionSettings get connectionSettings => ConnectionSettings(
    sslMode: dbSsl ? SslMode.verifyFull : SslMode.disable,
    applicationName: 'bula_cloud',
  );

  PoolSettings poolSettings({int max = 10}) => PoolSettings(
    maxConnectionCount: max,
    sslMode: dbSsl ? SslMode.verifyFull : SslMode.disable,
    applicationName: 'bula_cloud',
    // Each request sets its tenant with set_config(..., true), which ends
    // with its transaction; resetting the session is a second guard.
    resetSession: true,
  );
}

class ConfigError implements Exception {
  ConfigError(this.message);
  final String message;
  @override
  String toString() => 'Configuration error: $message';
}
