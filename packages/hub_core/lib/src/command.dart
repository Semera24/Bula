import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Outcome of one command, as returned to the caller.
enum CommandStatus {
  ok,
  duplicate,
  stale,
  forbidden,
  invalid,
  conflictState,
  idempotencyConflict,
  deviceRevoked,
  unauthenticated,
}

/// A command sent by a device to the hub. See docs/phase0/02 §4.1.
class CommandEnvelope {
  CommandEnvelope({
    required this.commandId,
    required this.tenantId,
    required this.branchId,
    required this.deviceId,
    required this.actorUserId,
    required this.type,
    required this.entityId,
    required this.expectedRevision,
    required this.issuedAtDevice,
    required this.payload,
    this.version = 1,
  });

  final int version;
  final String commandId;
  final String tenantId;
  final String branchId;
  final String deviceId;
  final String actorUserId;
  final String type;
  final String entityId;

  /// Revision the client last saw; 0 means "entity must not exist yet".
  final int expectedRevision;
  final String issuedAtDevice;
  final Map<String, Object?> payload;

  /// SHA-256 of the canonical JSON of [payload] plus the fields that define
  /// what the command does. Bound to [commandId] on first commit.
  String get payloadHash => sha256
      .convert(
        utf8.encode(
          canonicalJson({
            'type': type,
            'entity_id': entityId,
            'expected_revision': expectedRevision,
            'payload': payload,
          }),
        ),
      )
      .toString();

  Map<String, Object?> toJson() => {
    'v': version,
    'command_id': commandId,
    'tenant_id': tenantId,
    'branch_id': branchId,
    'device_id': deviceId,
    'actor_user_id': actorUserId,
    'type': type,
    'entity_id': entityId,
    'expected_revision': expectedRevision,
    'issued_at_device': issuedAtDevice,
    'payload': payload,
  };

  /// Throws [FormatException] when a field is missing or has the wrong type.
  static CommandEnvelope fromJson(Object? json) {
    if (json is! Map<String, Object?>) {
      throw const FormatException('command must be a JSON object');
    }
    String str(String key) {
      final v = json[key];
      if (v is! String || v.isEmpty) throw FormatException('missing $key');
      return v;
    }

    final rev = json['expected_revision'];
    if (rev is! int || rev < 0) {
      throw const FormatException('expected_revision must be int >= 0');
    }
    final payload = json['payload'];
    if (payload is! Map<String, Object?>) {
      throw const FormatException('payload must be an object');
    }
    final v = json['v'];
    return CommandEnvelope(
      version: v is int ? v : 1,
      commandId: str('command_id'),
      tenantId: str('tenant_id'),
      branchId: str('branch_id'),
      deviceId: str('device_id'),
      actorUserId: str('actor_user_id'),
      type: str('type'),
      entityId: str('entity_id'),
      expectedRevision: rev,
      issuedAtDevice: str('issued_at_device'),
      payload: payload,
    );
  }
}

/// What the hub answers. Stored for [CommandStatus.ok] and replayed as
/// [CommandStatus.duplicate] for an identical resend.
class CommandResult {
  const CommandResult({
    required this.status,
    this.seq,
    this.writerGeneration,
    this.revision,
    this.message,
    this.serverTime,
  });

  final CommandStatus status;
  final int? seq;
  final int? writerGeneration;
  final int? revision;
  final String? message;
  final String? serverTime;

  CommandResult asDuplicate() => CommandResult(
    status: CommandStatus.duplicate,
    seq: seq,
    writerGeneration: writerGeneration,
    revision: revision,
    message: message,
    serverTime: serverTime,
  );

  Map<String, Object?> toJson() => {
    'status': status.name,
    'seq': ?seq,
    'writer_generation': ?writerGeneration,
    'revision': ?revision,
    'message': ?message,
    'server_time': ?serverTime,
  };

  static CommandResult fromJson(Map<String, Object?> json) {
    final name = json['status'];
    final status = CommandStatus.values.firstWhere(
      (s) => s.name == name,
      orElse: () => throw FormatException('unknown status $name'),
    );
    return CommandResult(
      status: status,
      seq: json['seq'] as int?,
      writerGeneration: json['writer_generation'] as int?,
      revision: json['revision'] as int?,
      message: json['message'] as String?,
      serverTime: json['server_time'] as String?,
    );
  }

  /// HTTP status used by the LAN server for this result.
  int get httpStatus => switch (status) {
    CommandStatus.ok || CommandStatus.duplicate => 200,
    CommandStatus.stale ||
    CommandStatus.conflictState ||
    CommandStatus.idempotencyConflict => 409,
    CommandStatus.forbidden || CommandStatus.deviceRevoked => 403,
    CommandStatus.unauthenticated => 401,
    CommandStatus.invalid => 400,
  };
}

/// JSON with object keys sorted at every level, so equal payloads always
/// produce equal text (and equal hashes).
String canonicalJson(Object? value) {
  Object? sortKeys(Object? v) {
    if (v is Map) {
      final keys = v.keys.map((k) => k.toString()).toList()..sort();
      return {for (final k in keys) k: sortKeys(v[k])};
    }
    if (v is List) return [for (final e in v) sortKeys(e)];
    return v;
  }

  return jsonEncode(sortKeys(value));
}
