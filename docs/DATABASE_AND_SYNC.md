# Database and sync: one schema for the hub and the cloud

Status: 2026-12-20. Built and tested on both sides: the hub on SQLite, and the cloud on a local PostgreSQL 17 (schema, ingest, row-level security and constraints). Not yet on a Zergaw server: see "Not yet proven".

## The decision in one paragraph

The café hub keeps working offline on **SQLite** (encrypted, D-25). The cloud, on a **Zergaw Cloud Server** in Ethiopia, uses **PostgreSQL** (already chosen in D-04). Both databases get their business tables from **one definition**, `packages/hub_core/lib/src/schema.dart`. The hub sends its **events** to the cloud. The cloud applies them with **the same Dart rules** the hub used, so a payment, order or menu row has the same table, columns, keys and values in both places. The web apps (owner dashboard, guest QR menu) read the cloud copy.

## Why PostgreSQL on Zergaw

- Zergaw Cloud sells Ethiopian-hosted Cloud Servers: dedicated vCPU, RAM and SSD (https://zergaw.com/cloud-server/). That is a VPS, so we install PostgreSQL ourselves. Its shared hosting plans (https://zergaw.com/shared-hosting-platform/) normally offer only MySQL/MariaDB through a control panel, and Zergaw lists no managed PostgreSQL product. **So choose a Cloud Server plan, not shared hosting.** Bula does not buy anything: the owner chooses and pays for the plan.
- PostgreSQL gives row-level security, so one café can never read another café's rows even if API code has a bug. It also gives transactional DDL (a failed migration leaves nothing half-done) and strict types and CHECK constraints that match the hub's STRICT SQLite tables.
- Fallback if only shared hosting is possible: MySQL 8 can host the same tables, but has no row-level security. A MySQL dialect would be added to the same generator. Not built.

## What is shared

| Piece | File | Used by |
|---|---|---|
| Table definition (columns, types, checks, keys, indexes) | `lib/src/schema.dart` | hub migration v2, cloud SQL |
| Hub SQL (review copy) | `db/sqlite/hub_v2_domain.sql` (generated) | hub |
| Cloud SQL | `db/postgres/0001_bula_cloud.sql` (generated) | cloud |
| Business commands and checks | `lib/src/domain_commands.dart` | hub (cloud for guest QR later) |
| Event → entity state → rows | `lib/src/domain.dart` | hub SQLite, hub memory, cloud ingest |
| Money (santim, basis points, VAT included/added) | `lib/src/money.dart` | hub, cloud, apps |
| Cloud ingest (accept, de-duplicate, project) | `lib/src/sync.dart` | cloud |

Regenerate the SQL files with `dart run tool/gen_schema.dart` (from `packages/hub_core`). `test/schema_test.dart` fails when they are stale, or when the hub and cloud column lists differ.

## Business tables (domain schema v1)

Every row has `tenant_id, branch_id, id` first and `revision, last_seq, updated_at` last. The primary key is `(tenant_id, id)`, and foreign keys stay inside the tenant.

| Table | Holds | Notable rules |
|---|---|---|
| `menu_category` | category names (en/am), order, active | |
| `menu_item` | names, `price_santim`, available | price 0..100,000 birr |
| `dining_table` | label, area, seats, active | cannot be deactivated with an open visit |
| `tax_setting` | `service_bp`, `vat_bp`, `prices_include_vat`, `effective_from` | never edited; a change is a new row (orders point at the one they used) |
| `visit` | table, guest `code`, open/closed, who/when | one open visit per table; open codes unique; 6 characters without 0/O/1/I/L |
| `customer_order` | number, status, tax snapshot, subtotal/service/VAT/total in santim | totals computed by the hub from its menu; device prices ignored |
| `order_line` | item, name and price as ordered, qty, `ready_qty`, issue | `ready_qty <= qty` |
| `payment` | method, `amount_santim`, `tip_santim`, reference, recorded/voided | reference required except cash; one recorded payment per (method, reference); no overpaying the open balance; void needs approval and a reason |

Money columns are integer santim in both databases (`INTEGER` / `BIGINT`, `CHECK >= 0`). There is no NUMERIC, REAL or FLOAT anywhere; a test enforces this.

Representation differences, handled by the writer:

- Booleans are `0/1` in SQLite and `BOOLEAN` in PostgreSQL.
- Times are ISO-8601 UTC text in SQLite (a CHECK requires the `Z`) and `TIMESTAMPTZ` in PostgreSQL.

## Commands (hub)

| Command | Event | Permission (RBAC doc) |
|---|---|---|
| `menu_category.set`, `menu_item.set`, `dining_table.set` | same name | editMenuPrices (owner, manager) |
| `tax_setting.set` | `tax_setting.set` | paymentAccountSettings (owner only) |
| `visit.open` / `visit.close` | `visit.opened` / `visit.closed` | createOrder (waiter: own) / takePayment |
| `order.place` | `order.placed` | createOrder (waiter: own) |
| `order.mark_ready`, `order.report_issue` | `order.line_ready`, `order.line_issue` | kitchenPrep |
| `order.serve` | `order.served` | confirmServed (waiter: own orders only) |
| `payment.record` / `payment.void` | `payment.recorded` / `payment.voided` | takePayment / approveRefundVoid |

A visit closes only when every order is served and the recorded payments equal the total due. Tips are kept apart from the amount.

The kitchen stream gets orders with every `*_santim` field removed, at any depth (line prices too).

## Sync (hub → cloud)

1. The hub's `event` table is the outbox: `unsyncedEvents()` returns events in `seq` order.
2. The cloud's `CloudIngest.ingest` runs in one transaction. For each event it:
   - stores it in `sync_event`,
   - projects it onto `sync_entity` with `projectEntity`,
   - upserts the business rows with `domainRows` and `storedRow`, the same functions the hub's SQLite store uses.
3. Responses:
   - `accepted` with `receivedSeq`: the hub calls `markSynced(receivedSeq)`.
   - Resent events (a lost acknowledgement) must be identical. They are skipped, never applied twice.
   - `gap`: the hub resends from `receivedSeq + 1`.
   - `conflict`: same seq, different content. Never overwritten; needs investigation.
   - `staleWriter`: the hub is older than the branch's current writer generation (failover).
4. Row-level security: the API sets `bula.tenant_id` per transaction and connects as a role that does not own the tables.

Cloud → hub (guest QR orders, menu edits from the web dashboard) goes the other way as **commands** sent to the hub. The hub stays the only writer for a branch. Not built yet (BULA-501).

## Tests (all pass, 2026-12-19)

- `test/domain_test.dart` (both stores):
  - full order → kitchen partial ready → served → telebirr + cash → close;
  - device prices ignored;
  - overpay, reused reference and early close refused;
  - permission lanes (waiter, kitchen, cashier, manager);
  - a payment resent 100 times is recorded once;
  - bad input commits nothing;
  - tax change applies to new orders only;
  - kitchen sees no money;
  - SQLite: rows hold the right santim values;
  - editing, deleting or adding rows by hand is refused on open;
  - the database itself refuses negative money, unknown methods, cash with a reference, `ready_qty > qty`, bad timestamps and foreign keys to nothing.
- `test/schema_test.dart`: the generated files are current; hub migration v2 equals the generator output; hub and cloud tables have the same columns in the same order; RLS on every table; money columns are integers.
- `test/sync_test.dart`:
  - after uploading in batches of 3, every business table in the cloud stand-in equals the hub's, row for row;
  - a resent batch changes nothing;
  - a gap is refused and rolled back;
  - a forged event is a conflict;
  - a stale hub and an unknown branch are refused.
- `test/postgres_test.dart` (real PostgreSQL 17.12, local):
  - the schema applies, and every tenant table forces row-level security;
  - the ingest, uploading in batches of 3, ends with exactly the hub's rows in every table;
  - a resent batch changes nothing, and a gap is rolled back;
  - another tenant (or no tenant set) sees nothing and cannot insert into tenant A;
  - PostgreSQL refuses negative santim, unknown methods, a cash payment that carries a reference, `ready_qty > qty`, a visit marked open that still has a close time, VAT above 100 % and dangling foreign keys.

  It found one real bug: JSONB reorders keys, so a resent event looked like a conflict. Events are now compared as canonical JSON.
- `scripts/check.ps1`: all passed 2026-12-20 (hub_core 102 on the journal, 100 + 2 skipped on SQLite, both including the PostgreSQL tests; prototype 27; staff 1).

## Local PostgreSQL (development laptop)

- PostgreSQL 17 with pgAdmin 4 (EDB installer from winget's `PostgreSQL.PostgreSQL.17` entry, SHA-256 checked). It listens on **localhost only**, port 5432.
- The credentials are in `.env.postgres-dev` at the repo root. The file is ignored by Git and its values are never written into docs or chat. pgAdmin 4: add a server with host `localhost`, port `5432`, user `postgres` and the `PGPASSWORD` from that file.
- `test/postgres_test.dart` runs when that file and `psql` exist; otherwise it skips. In a throwaway database `bula_test` it:
  - applies `db/postgres/0001_bula_cloud.sql`;
  - creates the non-owner role `bula_api` (no superuser, no RLS bypass);
  - runs the cloud ingest through psql;
  - compares every business table with the hub's SQLite rows;
  - checks row-level security across two tenants;
  - checks that PostgreSQL's own constraints refuse bad money and states.
- The cloud ingest is async (`SyncDb` returns futures), as a real PostgreSQL driver is.
- `dart run tool/pg_seed_dev.dart` (from `packages/hub_core`) rebuilds the browsable database `bula_dev`:
  - the cloud schema;
  - two demo tenants;
  - one demo café's day, run on a real hub and synced through the cloud ingest. One visit is closed and paid. Another is open, with its order in the kitchen and partly paid in cash.

## Not yet proven

- **Not yet on a Zergaw server.** Tested on PostgreSQL 17.12 on this laptop. The server setup (TLS, backups, roles, firewall) is part of BULA-403/503.
- Cloud API and transport: the HTTPS endpoint, hub authentication and the hub-side upload loop. The cloud API language is open: see D-26.
- The prototype app still uses its in-memory demo store. Connecting the screens to the hub commands is the next build step (BULA-105/201/202).
- Stock, expenses, tip payouts, SMS payment matching and reports tables come in later schema versions.
- Key custody for the encrypted hub database (BULA-105/402).
