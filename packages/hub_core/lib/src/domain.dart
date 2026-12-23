/// How business events become entity state and table rows. Pure functions:
/// the hub (memory and SQLite) and the cloud apply the same rules to the
/// same events, so their tables hold the same rows.
library;

import 'schema.dart';

/// Event types that replace an entity's whole state.
const _replacing = {
  'menu_category.set',
  'menu_item.set',
  'dining_table.set',
  'tax_setting.set',
  'visit.opened',
  'order.placed',
  'payment.recorded',
  'adjustment.requested',
  'staff.enrolled',
  'device.paired',
};

/// Event types that change some fields of an existing entity.
const _merging = {
  'visit.closed',
  'visit.bill_requested',
  'order.served',
  'order.started',
  'order.rejected',
  'adjustment.decided',
  'payment.voided',
  'staff.updated',
};

/// `staff.roles_set` carries the new roles and delegations (plus who set
/// them, which is not entity state); `device.revoked` only marks revoked.
const _special = {'staff.roles_set', 'device.revoked'};

/// Event types that change one order line (by `line_no`), and optionally
/// the order's `status`.
const _lineEvents = {'order.line_ready', 'order.line_issue'};

/// True for events that have business rows (not spike, device or staff).
bool isDomainEvent(String type) =>
    _replacing.contains(type) ||
    _merging.contains(type) ||
    _special.contains(type) ||
    _lineEvents.contains(type);

/// Entity state after a business event. Throws [StateError] when the event
/// needs an entity that does not exist.
Map<String, Object?> projectDomain(
  Map<String, Object?>? previous,
  String type,
  Map<String, Object?> data,
) {
  if (_replacing.contains(type)) return _deepCopy(data);
  if (previous == null) {
    throw StateError('$type for an entity that does not exist');
  }
  if (_merging.contains(type)) return {...previous, ..._deepCopy(data)};
  if (type == 'staff.roles_set') {
    return {
      ...previous,
      'roles': _copyValue(data['roles']),
      'delegations': _copyValue(data['delegations']),
    };
  }
  if (type == 'device.revoked') return {...previous, 'revoked': true};
  if (_lineEvents.contains(type)) {
    final lineNo = data['line_no'];
    var found = false;
    final lines = <Object?>[];
    for (final l in previous['lines']! as List<Object?>) {
      final line = l! as Map<String, Object?>;
      if (line['line_no'] != lineNo) {
        lines.add(line);
        continue;
      }
      found = true;
      lines.add({
        ...line,
        for (final e in data.entries)
          if (e.key != 'line_no' && e.key != 'status' && e.key != 'order')
            e.key: e.value,
      });
    }
    if (!found) throw StateError('$type: no line $lineNo');
    // `order` (v3) carries order-level fields such as ready_at.
    final order = data['order'];
    return {
      ...previous,
      if (data.containsKey('status')) 'status': data['status'],
      if (order is Map<String, Object?>) ..._deepCopy(order),
      'lines': lines,
    };
  }
  throw ArgumentError('not a business event: $type');
}

Map<String, Object?> _deepCopy(Map<String, Object?> m) => {
  for (final e in m.entries) e.key: _copyValue(e.value),
};

Object? _copyValue(Object? v) => switch (v) {
  final Map<String, Object?> m => _deepCopy(m),
  final List<Object?> l => [for (final x in l) _copyValue(x)],
  _ => v,
};

/// One business row: table name, row id and the business columns (without
/// [commonCols] tenant/branch and [syncCols], which the writer adds).
typedef DomainRow = ({String table, String id, Map<String, Object?> cols});

/// Table an entity's rows go to, from the event type's prefix.
String domainTableFor(String type) => switch (type.split('.').first) {
  'order' => 'customer_order',
  'staff' => 'staff_member',
  'adjustment' => 'bill_adjustment',
  final p => p,
};

/// Rows for an entity in [state] after event [type]. An order gives its
/// `customer_order` row and one `order_line` row per line (id
/// `<order id>:<line_no>`).
List<DomainRow> domainRows(
  String type,
  String entityId,
  Map<String, Object?> state,
) {
  final table = domainTableFor(type);
  final spec = tableSpec(table);
  final rows = <DomainRow>[
    (table: table, id: entityId, cols: _pick(spec, state, table)),
  ];
  if (table == 'staff_member') {
    // One row per role and per permission, granted or not, so removing a
    // role is an update and the tables always hold the full picture.
    final roles = (state['roles']! as List<Object?>).toSet();
    final delegations = (state['delegations']! as List<Object?>).toSet();
    for (final r in staffRoleNames) {
      rows.add((
        table: 'staff_role',
        id: '$entityId:$r',
        cols: {'staff_id': entityId, 'role': r, 'granted': roles.contains(r)},
      ));
    }
    for (final p in permNames) {
      rows.add((
        table: 'staff_delegation',
        id: '$entityId:$p',
        cols: {
          'staff_id': entityId,
          'perm': p,
          'granted': delegations.contains(p),
        },
      ));
    }
  }
  if (table == 'customer_order') {
    final lineSpec = tableSpec('order_line');
    for (final l in state['lines']! as List<Object?>) {
      final line = {...(l! as Map<String, Object?>), 'order_id': entityId};
      rows.add((
        table: 'order_line',
        id: '$entityId:${line['line_no']}',
        cols: _pick(lineSpec, line, 'order_line'),
      ));
    }
  }
  return rows;
}

Map<String, Object?> _pick(
  TableSpec spec,
  Map<String, Object?> state,
  String table,
) {
  final out = <String, Object?>{};
  for (final c in spec.cols) {
    final v = state[c.name];
    if (v == null && !c.nullable) {
      throw StateError('$table.${c.name} missing');
    }
    out[c.name] = v;
  }
  return out;
}

/// The whole stored row: scope, id, business columns, then sync columns, in
/// table column order. Values are Dart values (bool stays bool).
Map<String, Object?> storedRow(
  DomainRow row, {
  required String tenantId,
  required String branchId,
  required int revision,
  required int seq,
  required String at,
}) => {
  'tenant_id': tenantId,
  'branch_id': branchId,
  'id': row.id,
  ...row.cols,
  'revision': revision,
  'last_seq': seq,
  'updated_at': at,
};
