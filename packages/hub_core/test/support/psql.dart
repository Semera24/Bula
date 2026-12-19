import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:hub_core/hub_core.dart';

/// Local development PostgreSQL settings from `.env.postgres-dev` at the
/// repository root (ignored by Git). Null when the file or psql is missing,
/// so PostgreSQL tests skip on machines without it.
class PgEnv {
  PgEnv._(this.values, this.psql);
  final Map<String, String> values;
  final String psql;

  static PgEnv? load() {
    final file = File('../../.env.postgres-dev');
    if (!file.existsSync()) return null;
    final values = <String, String>{
      for (final line in file.readAsLinesSync())
        if (line.contains('=') && !line.trimLeft().startsWith('#'))
          line.substring(0, line.indexOf('=')).trim(): line
              .substring(line.indexOf('=') + 1)
              .trim(),
    };
    final psql = [
      Platform.environment['BULA_PSQL'],
      r'C:\Program Files\PostgreSQL\17\bin\psql.exe',
      '/usr/bin/psql',
    ].whereType<String>().where((p) => File(p).existsSync()).firstOrNull;
    return psql == null ? null : PgEnv._(values, psql);
  }

  Map<String, String> envFor({required bool api}) => {
    'PGHOST': values['PGHOST']!,
    'PGPORT': values['PGPORT']!,
    'PGUSER': api ? values['BULA_API_USER']! : values['PGUSER']!,
    'PGPASSWORD': api ? values['BULA_API_PASSWORD']! : values['PGPASSWORD']!,
    'PGCLIENTENCODING': 'UTF8',
  };

  /// Runs [sql] (or a file) as one psql call; throws on any error.
  Future<String> run({
    required String database,
    String? sql,
    String? file,
    bool api = false,
  }) async {
    final r = await Process.run(
      psql,
      [
        '-X',
        '-q',
        '-A',
        '-t',
        '-v',
        'ON_ERROR_STOP=1',
        '-d',
        database,
        if (sql != null) ...['-c', sql],
        if (file != null) ...['-f', file],
      ],
      environment: envFor(api: api),
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    if (r.exitCode != 0) {
      throw StateError('psql failed (${r.exitCode}): ${r.stderr}');
    }
    return r.stdout as String;
  }
}

/// A [SyncDb] over one long-lived psql session, so [CloudIngest] runs its
/// real PostgreSQL SQL (with `$n` parameters inlined as quoted literals,
/// which is fine for tests only).
class PsqlSyncDb implements SyncDb {
  PsqlSyncDb._(this._p);

  final Process _p;
  final _out = <String>[];
  final _err = <String>[];
  Completer<void>? _outDone;
  Completer<void>? _errDone;
  static const _marker = '__BULA_END__';

  static Future<PsqlSyncDb> open(
    PgEnv env, {
    required String database,
    required bool api,
  }) async {
    final p = await Process.start(env.psql, [
      '-X',
      '-q',
      '-A',
      '-t',
      '-d',
      database,
    ], environment: env.envFor(api: api));
    p.stdin.encoding = utf8; // Amharic text; the default is the code page
    final db = PsqlSyncDb._(p);
    p.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((
      l,
    ) {
      if (l == _marker) {
        db._outDone?.complete();
      } else {
        db._out.add(l);
      }
    });
    p.stderr.transform(utf8.decoder).transform(const LineSplitter()).listen((
      l,
    ) {
      if (l == _marker) {
        db._errDone?.complete();
      } else {
        db._err.add(l);
      }
    });
    return db;
  }

  /// Sends [sql] and waits until psql has answered it. Returns stdout lines.
  Future<List<String>> send(String sql) async {
    _out.clear();
    _err.clear();
    _outDone = Completer();
    _errDone = Completer();
    _p.stdin.writeln('$sql;');
    _p.stdin.writeln('\\echo $_marker');
    _p.stdin.writeln('\\warn $_marker');
    await _p.stdin.flush();
    await Future.wait([_outDone!.future, _errDone!.future])
        .timeout(const Duration(seconds: 30));
    final errors = _err.where((l) => l.contains('ERROR')).toList();
    if (errors.isNotEmpty) throw PgError(errors.join('\n'));
    return List.of(_out);
  }

  @override
  Dialect get dialect => Dialect.postgres;

  @override
  Future<List<Map<String, Object?>>> select(
    String sql,
    List<Object?> params,
  ) async {
    final lines = await send(
      'SELECT row_to_json(q) FROM (${inlineParams(sql, params)}) q',
    );
    return [
      for (final l in lines)
        if (l.isNotEmpty) jsonDecode(l) as Map<String, Object?>,
    ];
  }

  @override
  Future<void> execute(String sql, List<Object?> params) async {
    await send(inlineParams(sql, params));
  }

  @override
  Future<void> transaction(Future<void> Function() body) async {
    await send('BEGIN');
    try {
      await body();
      await send('COMMIT');
    } catch (_) {
      await send('ROLLBACK');
      rethrow;
    }
  }

  Future<void> close() async {
    _p.stdin.writeln(r'\q');
    await _p.stdin.close();
    await _p.exitCode;
  }
}

class PgError implements Exception {
  PgError(this.message);
  final String message;
  @override
  String toString() => 'PgError: $message';
}

/// `$n` → quoted literal.
String inlineParams(String sql, List<Object?> params) =>
    sql.replaceAllMapped(RegExp(r'\$(\d+)'), (m) {
      final v = params[int.parse(m[1]!) - 1];
      return switch (v) {
        null => 'NULL',
        final bool b => b ? 'TRUE' : 'FALSE',
        final int i => '$i',
        final String s => "'${s.replaceAll("'", "''")}'",
        _ => throw ArgumentError('unsupported parameter $v'),
      };
    });
