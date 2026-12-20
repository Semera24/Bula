/// The one definition of Bula's business tables. The hub's SQLite schema and
/// the cloud's PostgreSQL schema are both generated from it, so a row the hub
/// writes has the same table, columns, keys and checks in the cloud. See
/// docs/DATABASE_AND_SYNC.md.
library;

import 'authz.dart';

/// Column kinds and how each dialect stores them.
enum ColType {
  /// UUID or other opaque id, text in both.
  id,
  text,

  /// Whole number (SQLite INTEGER, PostgreSQL BIGINT).
  int,

  /// Money in integer santim, never negative.
  santim,

  /// Rate in basis points, 0..10000.
  bp,

  /// SQLite INTEGER 0/1, PostgreSQL BOOLEAN.
  bool,

  /// UTC instant. SQLite TEXT ISO-8601 ending in Z, PostgreSQL TIMESTAMPTZ.
  ts,
}

class Col {
  const Col(
    this.name,
    this.type, {
    this.nullable = false,
    this.oneOf,
    this.min,
    this.refTable,
    this.since = 1,
  });

  final String name;
  final ColType type;

  /// Domain schema version that added this column. A column newer than its
  /// table is added with ALTER TABLE ... ADD COLUMN, so it must be nullable
  /// and may not refer to another table.
  final int since;
  final bool nullable;

  /// Allowed text values (CHECK ... IN).
  final List<String>? oneOf;

  /// Lower bound for int columns (CHECK >= min).
  final int? min;

  /// Domain table this id refers to, within the same tenant.
  final String? refTable;
}

class Index {
  const Index(this.name, this.cols, {this.unique = false, this.where});
  final String name;
  final List<String> cols;
  final bool unique;

  /// Partial index condition, written in SQL both dialects accept.
  final String? where;
}

class TableSpec {
  const TableSpec(
    this.name,
    this.cols, {
    this.indexes = const [],
    this.checks = const [],
    this.since = 1,
  });

  final String name;

  /// Domain schema version that added this table.
  final int since;

  /// Business columns. [commonCols] are added in front of them.
  final List<Col> cols;
  final List<Index> indexes;

  /// Extra table CHECK expressions valid in both dialects.
  final List<String> checks;

  /// Every column in stored order, as of [domainSchemaVersion].
  List<Col> get allCols => allColsAt(domainSchemaVersion);

  /// Columns as of domain [version], in stored order: scope, the table's
  /// first columns, sync columns, then columns added later (ALTER TABLE
  /// appends them, so a migrated and a fresh database have the same order).
  List<Col> allColsAt(int version) => [
    ...commonCols,
    for (final c in cols)
      if (c.since <= since) c,
    ...syncCols,
    for (var v = since + 1; v <= version; v++)
      for (final c in cols)
        if (c.since == v) c,
  ];

  /// Columns this table gains in domain [version] (none at creation).
  List<Col> addedIn(int version) => [
    if (version > since)
      for (final c in cols)
        if (c.since == version) c,
  ];
}

/// On every business row: tenant and branch scope plus the entity id.
/// Primary key is (tenant_id, id); ids are UUIDs made by the device or hub.
const commonCols = [
  Col('tenant_id', ColType.id),
  Col('branch_id', ColType.id),
  Col('id', ColType.id),
];

/// On every business row: where it came from in the hub's event log, so
/// sync can tell which copy is newer and the cloud can be rebuilt from events.
const syncCols = [
  Col('revision', ColType.int, min: 1),
  Col('last_seq', ColType.int, min: 1),
  Col('updated_at', ColType.ts),
];

const orderStatuses = ['submitted', 'ready', 'served', 'cancelled'];

/// Bill adjustments (v3): take order lines off the bill, or a discount.
const adjustmentKinds = ['line_void', 'discount'];
const adjustmentStatuses = ['pending', 'approved', 'rejected'];
const issueReasons = ['outOfStock', 'wrongItem', 'returned', 'other'];
const paymentMethods = ['cash', 'telebirr', 'cbe_birr', 'bank_transfer'];
const staffRoleNames = [
  'owner',
  'manager',
  'waiter',
  'cashier',
  'kitchen',
  'storekeeper',
  'accountant',
];
const deviceRoleNames = ['hub', 'pos', 'kitchen', 'paymentPhone', 'display'];

/// [Perm] names, in enum order.
final List<String> permNames = [for (final p in Perm.values) p.name];

/// Business tables, in foreign-key order. Append columns or tables only
/// through a new schema version (see [domainSchemaVersion]).
final List<TableSpec> domainTables = [
  TableSpec('menu_category', [
    Col('name_en', ColType.text),
    Col('name_am', ColType.text),
    Col('sort', ColType.int),
    Col('active', ColType.bool),
  ]),
  TableSpec(
    'menu_item',
    [
      Col('category_id', ColType.id, refTable: 'menu_category'),
      Col('name_en', ColType.text),
      Col('name_am', ColType.text),
      Col('price_santim', ColType.santim),
      Col('available', ColType.bool),
      Col('sort', ColType.int),
    ],
    indexes: [
      Index('menu_item_category', ['tenant_id', 'category_id']),
    ],
  ),
  TableSpec('dining_table', [
    Col('label', ColType.text),
    Col('area', ColType.text),
    Col('seats', ColType.int, min: 1),
    Col('active', ColType.bool),
  ]),
  TableSpec('tax_setting', [
    Col('service_bp', ColType.bp),
    Col('vat_bp', ColType.bp),
    Col('prices_include_vat', ColType.bool),
    Col('effective_from', ColType.ts),
  ]),
  TableSpec(
    'visit',
    [
      Col('table_id', ColType.id, refTable: 'dining_table'),
      // Short code printed on the guest QR for this visit only.
      Col('code', ColType.text),
      Col('status', ColType.text, oneOf: ['open', 'closed']),
      Col('opened_by', ColType.id),
      Col('opened_at', ColType.ts),
      Col('closed_by', ColType.id, nullable: true),
      Col('closed_at', ColType.ts, nullable: true),
    ],
    indexes: [
      Index(
        'visit_open_table',
        ['tenant_id', 'branch_id', 'table_id'],
        unique: true,
        where: "status = 'open'",
      ),
      Index(
        'visit_open_code',
        ['tenant_id', 'branch_id', 'code'],
        unique: true,
        where: "status = 'open'",
      ),
    ],
    checks: ["(status = 'open') = (closed_at IS NULL)"],
  ),
  TableSpec(
    'customer_order',
    [
      Col('visit_id', ColType.id, refTable: 'visit'),
      Col('number', ColType.int, min: 1),
      Col('status', ColType.text, oneOf: orderStatuses),
      Col('placed_by', ColType.id),
      Col('placed_at', ColType.ts),
      Col('tax_setting_id', ColType.id, refTable: 'tax_setting'),
      // Snapshot of the tax setting when placed.
      Col('service_bp', ColType.bp),
      Col('vat_bp', ColType.bp),
      Col('prices_include_vat', ColType.bool),
      Col('subtotal_santim', ColType.santim),
      Col('service_santim', ColType.santim),
      Col('vat_santim', ColType.santim),
      Col('total_santim', ColType.santim),
      Col('served_by', ColType.id, nullable: true),
      Col('served_at', ColType.ts, nullable: true),
      // v3: kitchen timings and refusal; paper orders typed in later.
      Col('started_by', ColType.id, nullable: true, since: 3),
      Col('started_at', ColType.ts, nullable: true, since: 3),
      Col('ready_at', ColType.ts, nullable: true, since: 3),
      Col('cancelled_by', ColType.id, nullable: true, since: 3),
      Col('cancelled_at', ColType.ts, nullable: true, since: 3),
      Col('cancel_reason', ColType.text, nullable: true, since: 3),
      // When a paper order was entered (placed_at is the paper time).
      Col('entered_late_at', ColType.ts, nullable: true, since: 3),
    ],
    indexes: [
      Index('customer_order_visit', ['tenant_id', 'visit_id']),
      Index('customer_order_number', [
        'tenant_id',
        'branch_id',
        'number',
      ], unique: true),
    ],
  ),
  TableSpec(
    'order_line',
    [
      Col('order_id', ColType.id, refTable: 'customer_order'),
      Col('line_no', ColType.int, min: 1),
      Col('item_id', ColType.id, refTable: 'menu_item'),
      // Name and price as ordered, so menu edits never rewrite a bill.
      Col('name_en', ColType.text),
      Col('name_am', ColType.text),
      Col('unit_price_santim', ColType.santim),
      Col('qty', ColType.int, min: 1),
      Col('ready_qty', ColType.int, min: 0),
      Col('issue', ColType.text, nullable: true, oneOf: issueReasons),
      Col('note', ColType.text),
    ],
    indexes: [
      Index('order_line_order', [
        'tenant_id',
        'order_id',
        'line_no',
      ], unique: true),
    ],
    checks: ['ready_qty <= qty'],
  ),
  TableSpec(
    'payment',
    [
      Col('visit_id', ColType.id, refTable: 'visit'),
      Col('method', ColType.text, oneOf: paymentMethods),
      Col('amount_santim', ColType.santim),
      Col('tip_santim', ColType.santim),
      // Provider transaction reference; null for cash.
      Col('reference', ColType.text, nullable: true),
      Col('status', ColType.text, oneOf: ['recorded', 'voided']),
      Col('received_by', ColType.id),
      Col('received_at', ColType.ts),
      Col('voided_by', ColType.id, nullable: true),
      Col('voided_at', ColType.ts, nullable: true),
      Col('void_reason', ColType.text, nullable: true),
      // v3: when a paper payment was entered (received_at is paper time).
      Col('entered_late_at', ColType.ts, nullable: true, since: 3),
    ],
    indexes: [
      Index('payment_visit', ['tenant_id', 'visit_id']),
      Index(
        'payment_reference',
        ['tenant_id', 'method', 'reference'],
        unique: true,
        where: "reference IS NOT NULL AND status = 'recorded'",
      ),
    ],
    checks: [
      'amount_santim > 0',
      "(method = 'cash') = (reference IS NULL)",
      "(status = 'voided') = (voided_at IS NOT NULL)",
    ],
  ),
  // ---- v2: staff, roles, delegations and devices (RBAC in the database).
  // Every role and permission gets a row with `granted`, so a role removed
  // later is an update (granted = false), never a missing row.
  TableSpec('staff_member', [
    Col('name', ColType.text),
    Col('active', ColType.bool),
  ], since: 2),
  TableSpec(
    'staff_role',
    [
      Col('staff_id', ColType.id, refTable: 'staff_member'),
      Col('role', ColType.text, oneOf: staffRoleNames),
      Col('granted', ColType.bool),
    ],
    indexes: [
      Index('staff_role_unique', [
        'tenant_id',
        'staff_id',
        'role',
      ], unique: true),
    ],
    since: 2,
  ),
  TableSpec(
    'staff_delegation',
    [
      Col('staff_id', ColType.id, refTable: 'staff_member'),
      Col('perm', ColType.text, oneOf: permNames),
      Col('granted', ColType.bool),
    ],
    indexes: [
      Index('staff_delegation_unique', [
        'tenant_id',
        'staff_id',
        'perm',
      ], unique: true),
    ],
    since: 2,
  ),
  TableSpec('device', [
    Col('label', ColType.text),
    Col('role', ColType.text, oneOf: deviceRoleNames),
    Col('revoked', ColType.bool),
  ], since: 2),
  // ---- v3: bill adjustments. Taking food off a bill or giving a discount
  // is asked for by one person and approved by another (or the owner).
  // Approved adjustments lower what the visit owes; the orders themselves
  // keep their prices as ordered.
  TableSpec(
    'bill_adjustment',
    [
      Col('visit_id', ColType.id, refTable: 'visit'),
      Col('kind', ColType.text, oneOf: adjustmentKinds),
      Col('order_id', ColType.id, nullable: true, refTable: 'customer_order'),
      Col('line_no', ColType.int, nullable: true, min: 1),
      Col('qty', ColType.int, nullable: true, min: 1),
      Col('amount_santim', ColType.santim),
      Col('reason', ColType.text),
      Col('status', ColType.text, oneOf: adjustmentStatuses),
      Col('requested_by', ColType.id),
      Col('requested_at', ColType.ts),
      Col('decided_by', ColType.id, nullable: true),
      Col('decided_at', ColType.ts, nullable: true),
    ],
    indexes: [
      Index('bill_adjustment_visit', ['tenant_id', 'visit_id']),
    ],
    checks: [
      'amount_santim > 0',
      "(kind = 'line_void') = (order_id IS NOT NULL AND line_no IS NOT NULL "
          'AND qty IS NOT NULL)',
      "(status = 'pending') = (decided_at IS NULL)",
    ],
    since: 3,
  ),
];

/// Version of [domainTables]. The hub stores it as part of
/// `PRAGMA user_version`; the cloud in `schema_version`.
const domainSchemaVersion = 3;

TableSpec tableSpec(String name) =>
    domainTables.firstWhere((t) => t.name == name);

enum Dialect { sqlite, postgres }

String _sqlType(ColType t, Dialect d) => switch ((t, d)) {
  (ColType.id || ColType.text, _) => 'TEXT',
  (ColType.int || ColType.santim, Dialect.sqlite) => 'INTEGER',
  (ColType.int || ColType.santim, Dialect.postgres) => 'BIGINT',
  (ColType.bp, _) => 'INTEGER',
  (ColType.bool, Dialect.sqlite) => 'INTEGER',
  (ColType.bool, Dialect.postgres) => 'BOOLEAN',
  (ColType.ts, Dialect.sqlite) => 'TEXT',
  (ColType.ts, Dialect.postgres) => 'TIMESTAMPTZ',
};

String _colDdl(Col c, Dialect d) {
  final checks = <String>[
    if (c.type == ColType.santim) '${c.name} >= 0',
    if (c.type == ColType.bp) '${c.name} BETWEEN 0 AND 10000',
    if (c.type == ColType.bool && d == Dialect.sqlite) '${c.name} IN (0, 1)',
    // ISO-8601 UTC with a Z, as Dart's toIso8601String() writes it.
    if (c.type == ColType.ts && d == Dialect.sqlite)
      "${c.name} GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T*Z'",
    if (c.min != null) '${c.name} >= ${c.min}',
    if (c.oneOf != null)
      '${c.name} IN (${c.oneOf!.map((v) => "'$v'").join(', ')})',
    if (c.type == ColType.id) "${c.name} <> ''",
  ];
  final b = StringBuffer('${c.name} ${_sqlType(c.type, d)}');
  if (!c.nullable) b.write(' NOT NULL');
  for (final ck in checks) {
    b.write(' CHECK ($ck)');
  }
  return b.toString();
}

/// CREATE TABLE and CREATE INDEX statements for [t], with its columns as of
/// domain [version] (default: the latest).
List<String> tableDdl(TableSpec t, Dialect d, {int? version}) {
  final cols = t.allColsAt(version ?? domainSchemaVersion);
  final parts = [
    for (final c in cols) _colDdl(c, d),
    'PRIMARY KEY (tenant_id, id)',
    for (final c in cols)
      if (c.refTable != null)
        'FOREIGN KEY (tenant_id, ${c.name}) '
            'REFERENCES ${c.refTable} (tenant_id, id)',
    for (final ck in t.checks) 'CHECK ($ck)',
  ];
  final strict = d == Dialect.sqlite ? ' STRICT' : '';
  return [
    'CREATE TABLE ${t.name} (\n  ${parts.join(',\n  ')}\n)$strict',
    for (final i in t.indexes)
      'CREATE ${i.unique ? 'UNIQUE ' : ''}INDEX ${i.name} '
          'ON ${t.name} (${i.cols.join(', ')})'
          '${i.where == null ? '' : ' WHERE ${i.where}'}',
    // Sync: "what changed after seq N" for each table.
    'CREATE INDEX ${t.name}_sync ON ${t.name} (tenant_id, branch_id, last_seq)',
  ];
}

/// All business-table statements for [d], in foreign-key order.
/// Business-table statements for [d], in foreign-key order: all versions,
/// or only the tables added in [version].
List<String> domainDdl(Dialect d, {int? version}) => [
  for (final t in domainTables)
    if (version == null)
      ...tableDdl(t, d)
    else if (t.since == version)
      ...tableDdl(t, d, version: version)
    else if (t.since < version)
      ...addColumnDdl(t, d, version),
];

/// ALTER TABLE statements for the columns [t] gains in [version].
List<String> addColumnDdl(TableSpec t, Dialect d, int version) => [
  for (final c in t.addedIn(version))
    if (!c.nullable || c.refTable != null)
      throw StateError(
        '${t.name}.${c.name}: added columns must be nullable '
        'without a table reference',
      )
    else
      'ALTER TABLE ${t.name} ADD COLUMN ${_colDdl(c, d)}',
];

/// The full cloud (PostgreSQL) schema: tenants, branches, the event log
/// received from hubs, then the same business tables as the hub, with
/// row-level security so one tenant's session never reads another's rows.
/// Cloud migration 0001: the v1 schema.
String postgresSchema() {
  final b = StringBuffer()
    ..writeln('-- GENERATED by packages/hub_core/tool/gen_schema.dart')
    ..writeln('-- from lib/src/schema.dart. Do not edit by hand.')
    ..writeln('-- Bula cloud schema, domain schema v1.')
    ..writeln('-- PostgreSQL 15 or newer.')
    ..writeln()
    ..writeln('BEGIN;')
    ..writeln()
    ..writeln(
      'CREATE TABLE schema_version (\n'
      '  id INTEGER PRIMARY KEY CHECK (id = 1),\n'
      '  domain_version INTEGER NOT NULL,\n'
      '  applied_at TIMESTAMPTZ NOT NULL DEFAULT now()\n'
      ');',
    )
    ..writeln(
      'INSERT INTO schema_version (id, domain_version) '
      'VALUES (1, 1);',
    )
    ..writeln()
    ..writeln(
      'CREATE TABLE tenant (\n'
      "  id TEXT PRIMARY KEY CHECK (id <> ''),\n"
      '  name TEXT NOT NULL,\n'
      "  status TEXT NOT NULL CHECK (status IN ('trial', 'active', "
      "'suspended', 'closed')),\n"
      '  created_at TIMESTAMPTZ NOT NULL DEFAULT now()\n'
      ');',
    )
    ..writeln(
      'CREATE TABLE branch (\n'
      '  tenant_id TEXT NOT NULL REFERENCES tenant (id),\n'
      "  id TEXT NOT NULL CHECK (id <> ''),\n"
      '  name TEXT NOT NULL,\n'
      '  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),\n'
      '  PRIMARY KEY (tenant_id, id)\n'
      ');',
    )
    ..writeln();
  for (final s in cloudSyncDdl(Dialect.postgres)) {
    b.writeln('$s;');
  }
  for (final t in const ['branch_hub', 'sync_event', 'sync_entity']) {
    b.writeln(
      'ALTER TABLE $t ADD FOREIGN KEY (tenant_id, branch_id) '
      'REFERENCES branch (tenant_id, id);',
    );
  }
  b.writeln();
  for (final t in domainTables.where((t) => t.since == 1)) {
    for (final s in tableDdl(t, Dialect.postgres, version: 1)) {
      b.writeln('$s;');
    }
    b.writeln(
      'ALTER TABLE ${t.name} ADD FOREIGN KEY (tenant_id, branch_id) '
      'REFERENCES branch (tenant_id, id);',
    );
    b.writeln();
  }
  final scoped = [
    'branch',
    'branch_hub',
    'sync_event',
    'sync_entity',
    for (final t in domainTables)
      if (t.since == 1) t.name,
  ];
  b
    ..writeln(
      '-- Tenant isolation. The API sets bula.tenant_id per transaction',
    )
    ..writeln("-- (SET LOCAL bula.tenant_id = '...') and connects as a role")
    ..writeln('-- that does not own these tables, so the policies apply.');
  for (final t in scoped) {
    b
      ..writeln('ALTER TABLE $t ENABLE ROW LEVEL SECURITY;')
      ..writeln('ALTER TABLE $t FORCE ROW LEVEL SECURITY;')
      ..writeln(
        'CREATE POLICY ${t}_tenant ON $t '
        "USING (tenant_id = current_setting('bula.tenant_id', true)) "
        "WITH CHECK (tenant_id = current_setting('bula.tenant_id', true));",
      );
  }
  b
    ..writeln()
    ..writeln('COMMIT;');
  return b.toString();
}

/// The hub's tables for one domain [version], as a reviewable SQL file
/// (the statements that hub migration runs).
String sqliteDomainSchema(int version) {
  final b = StringBuffer()
    ..writeln('-- GENERATED by packages/hub_core/tool/gen_schema.dart')
    ..writeln('-- from lib/src/schema.dart. Do not edit by hand.')
    ..writeln('-- Bula hub (SQLite) tables added in domain schema v$version.')
    ..writeln();
  for (final s in hubDomainMigration(version)) {
    b
      ..writeln('$s;')
      ..writeln();
  }
  return b.toString();
}

/// Statements of the hub migration that adds domain [version].
List<String> hubDomainMigration(int version) => [
  ...domainDdl(Dialect.sqlite, version: version),
  if (version == 2) ...referenceDdl(),
];

/// Cloud migration 0002: staff, roles, delegations, devices and the RBAC
/// reference tables.
String postgresSchemaV2() {
  final b = StringBuffer()
    ..writeln('-- GENERATED by packages/hub_core/tool/gen_schema.dart')
    ..writeln('-- from lib/src/schema.dart. Do not edit by hand.')
    ..writeln('-- Bula cloud schema: domain schema v1 -> v2.')
    ..writeln()
    ..writeln('BEGIN;')
    ..writeln();
  final added = domainTables.where((t) => t.since == 2).toList();
  for (final t in added) {
    for (final s in tableDdl(t, Dialect.postgres, version: 2)) {
      b.writeln('$s;');
    }
    b
      ..writeln(
        'ALTER TABLE ${t.name} ADD FOREIGN KEY (tenant_id, branch_id) '
        'REFERENCES branch (tenant_id, id);',
      )
      ..writeln('ALTER TABLE ${t.name} ENABLE ROW LEVEL SECURITY;')
      ..writeln('ALTER TABLE ${t.name} FORCE ROW LEVEL SECURITY;')
      ..writeln(
        'CREATE POLICY ${t.name}_tenant ON ${t.name} '
        "USING (tenant_id = current_setting('bula.tenant_id', true)) "
        "WITH CHECK (tenant_id = current_setting('bula.tenant_id', true));",
      )
      ..writeln();
  }
  b.writeln(
    '-- RBAC reference (same rows on every hub and in the cloud; the code in '
    'authz.dart is the source).',
  );
  for (final s in referenceDdl()) {
    b.writeln('$s;');
  }
  b
    ..writeln()
    ..writeln(
      'UPDATE schema_version SET domain_version = 2, applied_at = now();',
    )
    ..writeln()
    ..writeln('COMMIT;');
  return b.toString();
}

/// The permission matrix as data: which role has which grant on which
/// permission, and which device kinds may use which permission. Not tenant
/// data: identical everywhere, generated from [rbacMatrix] and
/// [deviceCeiling]. Valid SQL in both dialects.
List<String> referenceDdl() {
  String names(List<String> v) => v.map((x) => "'$x'").join(', ');
  return [
    'CREATE TABLE rbac_grant (\n'
        '  role TEXT NOT NULL CHECK (role IN (${names(staffRoleNames)})),\n'
        '  perm TEXT NOT NULL CHECK (perm IN (${names(permNames)})),\n'
        "  grant_kind TEXT NOT NULL CHECK (grant_kind IN ('allow', "
        "'delegated', 'own')),\n"
        '  PRIMARY KEY (role, perm)\n'
        ')',
    'CREATE TABLE device_ceiling (\n'
        '  device_role TEXT NOT NULL CHECK (device_role IN '
        '(${names(deviceRoleNames)})),\n'
        '  perm TEXT NOT NULL CHECK (perm IN (${names(permNames)})),\n'
        '  PRIMARY KEY (device_role, perm)\n'
        ')',
    'INSERT INTO rbac_grant (role, perm, grant_kind) VALUES\n  ${[for (final MapEntry(key: perm, value: grants) in rbacMatrix.entries)
      for (final MapEntry(key: role, value: grant) in grants.entries)
        if (grant != Grant.deny) "('${role.name}', '${perm.name}', '${grant.name}')"].join(',\n  ')}',
    'INSERT INTO device_ceiling (device_role, perm) VALUES\n  ${[for (final MapEntry(key: role, value: perms) in deviceCeiling.entries)
      for (final p in perms) "('${role.name}', '${p.name}')"].join(',\n  ')}',
  ];
}

/// Generated files, by path relative to packages/hub_core.
Map<String, String> generatedSchemaFiles() => {
  '../../db/sqlite/hub_v2_domain.sql': sqliteDomainSchema(1),
  '../../db/sqlite/hub_v3_staff_rbac.sql': sqliteDomainSchema(2),
  '../../db/postgres/0001_bula_cloud.sql': postgresSchema(),
  '../../db/postgres/0002_staff_rbac.sql': postgresSchemaV2(),
  '../../db/sqlite/hub_v4_kitchen_bills.sql': sqliteDomainSchema(3),
  '../../db/postgres/0003_kitchen_bills.sql': postgresSchemaV3(),
};

/// Cloud migration 0003: kitchen timings, late paper entry, bill
/// adjustments.
String postgresSchemaV3() {
  final b = StringBuffer()
    ..writeln('-- GENERATED by packages/hub_core/tool/gen_schema.dart')
    ..writeln('-- from lib/src/schema.dart. Do not edit by hand.')
    ..writeln('-- Bula cloud schema: domain schema v2 -> v3.')
    ..writeln()
    ..writeln('BEGIN;')
    ..writeln();
  for (final t in domainTables) {
    if (t.since == 3) {
      for (final s in tableDdl(t, Dialect.postgres, version: 3)) {
        b.writeln('$s;');
      }
      b
        ..writeln(
          'ALTER TABLE ${t.name} ADD FOREIGN KEY (tenant_id, branch_id) '
          'REFERENCES branch (tenant_id, id);',
        )
        ..writeln('ALTER TABLE ${t.name} ENABLE ROW LEVEL SECURITY;')
        ..writeln('ALTER TABLE ${t.name} FORCE ROW LEVEL SECURITY;')
        ..writeln(
          'CREATE POLICY ${t.name}_tenant ON ${t.name} '
          "USING (tenant_id = current_setting('bula.tenant_id', true)) "
          "WITH CHECK (tenant_id = current_setting('bula.tenant_id', true));",
        )
        ..writeln();
    } else {
      for (final s in addColumnDdl(t, Dialect.postgres, 3)) {
        b.writeln('$s;');
      }
    }
  }
  b
    ..writeln()
    ..writeln(
      'UPDATE schema_version SET domain_version = 3, applied_at = now();',
    )
    ..writeln()
    ..writeln('COMMIT;');
  return b.toString();
}

/// SQL for the cloud-only sync tables (branch_hub, sync_event, sync_entity)
/// in [d]. The business tables come from [domainDdl].
List<String> cloudSyncDdl(Dialect d) {
  final big = d == Dialect.postgres ? 'BIGINT' : 'INTEGER';
  final json = d == Dialect.postgres ? 'JSONB' : 'TEXT';
  final ts = d == Dialect.postgres ? 'TIMESTAMPTZ' : 'TEXT';
  return [
    'CREATE TABLE branch_hub (\n'
        '  tenant_id TEXT NOT NULL,\n'
        '  branch_id TEXT NOT NULL,\n'
        '  hub_id TEXT NOT NULL,\n'
        '  writer_generation $big NOT NULL CHECK (writer_generation >= 1),\n'
        '  received_seq $big NOT NULL DEFAULT 0 CHECK (received_seq >= 0),\n'
        '  PRIMARY KEY (tenant_id, branch_id)\n'
        ')',
    'CREATE TABLE sync_event (\n'
        '  tenant_id TEXT NOT NULL,\n'
        '  branch_id TEXT NOT NULL,\n'
        '  seq $big NOT NULL CHECK (seq >= 1),\n'
        '  hub_id TEXT NOT NULL,\n'
        '  writer_generation $big NOT NULL,\n'
        '  type TEXT NOT NULL,\n'
        '  entity_id TEXT NOT NULL,\n'
        '  revision $big NOT NULL CHECK (revision >= 1),\n'
        '  data $json NOT NULL,\n'
        '  committed_at $ts NOT NULL,\n'
        '  PRIMARY KEY (tenant_id, branch_id, seq),\n'
        '  UNIQUE (tenant_id, entity_id, revision)\n'
        ')',
    '-- Latest state of every entity, to project the next event onto.\n'
        'CREATE TABLE sync_entity (\n'
        '  tenant_id TEXT NOT NULL,\n'
        '  branch_id TEXT NOT NULL,\n'
        '  id TEXT NOT NULL,\n'
        '  revision $big NOT NULL CHECK (revision >= 1),\n'
        '  state $json NOT NULL,\n'
        '  last_seq $big NOT NULL,\n'
        '  PRIMARY KEY (tenant_id, id)\n'
        ')',
  ];
}
