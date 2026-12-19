import 'domain.dart';
import 'journal.dart';

/// Durable storage under the hub (BULA-104).
///
/// The hub talks to storage in *records*: maps with a `k` key —
/// `genesis` (first record: hub identity, devices, actors), `boot`, `cmd`
/// (one committed command: id, binding, stored result, event) and `audit`
/// (one authorization denial). [append] returns only once the record is
/// durable. [load] returns every committed record, genesis first, then
/// boots, commands in event `seq` order and audit entries. A store never
/// returns half a record.
abstract interface class HubStore {
  List<Map<String, Object?>> load();
  void append(Map<String, Object?> record);
  void close();
}

/// The BULA-102 JSON-lines journal (spike only). Kept so the Android spike
/// app keeps working until it moves to [SqliteHubStore].
class JournalHubStore implements HubStore {
  JournalHubStore._(this._journal, this._records);

  factory JournalHubStore.open(String path) {
    final (journal, records) = Journal.open(path);
    return JournalHubStore._(journal, records);
  }

  final Journal _journal;
  List<Map<String, Object?>>? _records;

  @override
  List<Map<String, Object?>> load() {
    final r = _records ?? const [];
    _records = null; // read once, at open
    return r;
  }

  @override
  void append(Map<String, Object?> record) => _journal.append(record);

  @override
  void close() => _journal.close();
}

/// Entity state after [eventType] with [data] is applied to [previous].
/// The single projection rule, used by the hub in memory and by the SQLite
/// store's `entity` table, so the two can be compared on open.
Map<String, Object?> projectEntity(
  Map<String, Object?>? previous,
  String eventType,
  Map<String, Object?> data,
) {
  if (isDomainEvent(eventType)) {
    return projectDomain(previous, eventType, data);
  }
  if (eventType == 'order.status') {
    if (previous == null) {
      throw StateError('order.status for an order that does not exist');
    }
    // Only the status changes; the submitter ('actor') stays.
    return {...previous, 'status': data['status']};
  }
  return Map.of(data);
}
