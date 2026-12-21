/// The owner's day report from the cloud copy (W3). Loads the synced
/// entity states a [dayReport] needs for one branch and day, under the
/// café's row-level security, and runs hub_core's own [dayReport] on them,
/// so the numbers equal the hub's.
library;

import 'dart:convert';

import 'package:hub_core/hub_core.dart';
import 'package:postgres/postgres.dart';

import 'db.dart';

class Branch {
  const Branch(this.id, this.name);
  final String id;
  final String name;
}

/// The café's branches, by name.
Future<List<Branch>> branchesOf(Pool<Object?> pool, String tenantId) =>
    inTenant(pool, tenantId, (tx) async {
      final r = await rows(tx, 'SELECT id, name FROM branch ORDER BY name, id');
      return [
        for (final b in r) Branch(b['id']! as String, b['name']! as String),
      ];
    });

/// [dayReport] for [branchId] over [from]..[to] from the synced states.
Future<DayReport> cloudDayReport(
  Pool<Object?> pool, {
  required String tenantId,
  required String branchId,
  required DateTime from,
  required DateTime to,
}) => inTenant(pool, tenantId, (tx) async {
  final states = <String, Map<String, Object?>>{};
  final ids = <String, List<String>>{};
  final range = [
    branchId,
    from.toUtc().toIso8601String(),
    to.toUtc().toIso8601String(),
  ];

  // Conditions use $1 = branch, $2 = from, $3 = to (to excluded).
  String day(String col) =>
      '($col >= \$2::timestamptz AND $col < \$3::timestamptz)';
  final where = {
    'staff_member': 'TRUE',
    'dining_table': 'TRUE',
    'customer_order': "${day('t.placed_at')} OR t.status = 'submitted'",
    'payment': day('t.received_at'),
    'bill_adjustment': "t.status = 'pending' OR ${day('t.decided_at')}",
    'visit':
        "t.status = 'open' OR t.id IN ("
        'SELECT visit_id FROM customer_order WHERE branch_id = \$1 AND '
        "(${day('placed_at')} OR status = 'submitted') "
        'UNION SELECT visit_id FROM payment WHERE branch_id = \$1 AND '
        '${day('received_at')} '
        'UNION SELECT visit_id FROM bill_adjustment WHERE branch_id = \$1 AND '
        "(status = 'pending' OR ${day('decided_at')}))",
  };
  for (final MapEntry(key: table, value: cond) in where.entries) {
    final r = await rows(
      tx,
      'SELECT e.id, e.state FROM $table t JOIN sync_entity e '
      'ON e.tenant_id = t.tenant_id AND e.id = t.id '
      'WHERE t.branch_id = \$1 AND \$2::timestamptz IS NOT NULL AND '
      '\$3::timestamptz IS NOT NULL AND ($cond) ORDER BY t.last_seq',
      range,
    );
    final list = ids[table] = [];
    for (final row in r) {
      final id = row['id']! as String;
      final s = row['state'];
      states[id] = switch (s) {
        final String text => (jsonDecode(text) as Map).cast<String, Object?>(),
        final Map<Object?, Object?> m => m.cast<String, Object?>(),
        _ => throw StateError('entity $id has no state'),
      };
      list.add(id);
    }
  }
  return dayReport(
    DomainView(
      stateOf: (id) => states[id],
      idsOf: (table) => ids[table] ?? const [],
    ),
    from,
    to,
  );
});
