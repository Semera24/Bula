# Database and sync: one schema for the hub and the cloud

Status: 2026-12-20. Built and tested on both sides: the hub on SQLite, and the cloud on a local PostgreSQL 17 (schema, ingest, row-level security and constraints). Not yet on a Zergaw server: see "Not yet proven".

## One database or two? (owner question, 2026-12-20)

**One database design, two live copies, kept the same by sync.** Not two different databases.

| Copy | Where | Engine | Used by | Why it exists |
|---|---|---|---|---|
| Café copy | the hub phone in the café | SQLite (encrypted) | the staff phones (waiter, cashier, kitchen) over the café Wi-Fi | the café keeps taking orders and payments when the internet is down |
| Cloud copy | the Zergaw Cloud Server | PostgreSQL | the web apps (owner dashboard, guest QR menu) through the cloud API | the owner sees the café from anywhere; guests use the QR menu |

Both copies have the same tables and columns, generated from one file (`schema.dart`). The hub sends every change as an event; the cloud applies it with the same Dart code, so the rows end up identical (tests compare them table by table). `bula_dev` in pgAdmin is the cloud copy on this laptop. The café copy is a file on the hub phone, not in pgAdmin.

A staff phone does not talk to the cloud directly: if it did, an internet outage would stop the café. The web apps do not talk to the hub directly: the hub is inside the café's Wi-Fi and is not reachable from the internet.

## The decision in one paragraph

The café hub keeps working offline on **SQLite** (encrypted, D-25). The cloud, on a **Zergaw Cloud Server** in Ethiopia, uses **PostgreSQL** (already chosen in D-04). Both databases get their business tables from **one definition**, `packages/hub_core/lib/src/schema.dart`. The hub sends its **events** to the cloud. The cloud applies them with **the same Dart rules** the hub used, so a payment, order or menu row has the same table, columns, keys and values in both places. The web apps (owner dashboard, guest QR menu) read the cloud copy.

## Why PostgreSQL on Zergaw

> Note (D-35, 2026-12-21): the first host is now a Contabo VPS shared with Weraje Ale; Zergaw is the in-country fallback. The reasons for PostgreSQL below still hold.

- Zergaw Cloud sells Ethiopian-hosted Cloud Servers: dedicated vCPU, RAM and SSD (https://zergaw.com/cloud-server/). That is a VPS, so we install PostgreSQL ourselves. Its shared hosting plans (https://zergaw.com/shared-hosting-platform/) normally offer only MySQL/MariaDB through a control panel, and Zergaw lists no managed PostgreSQL product. **So choose a Cloud Server plan, not shared hosting.** Bula does not buy anything: the owner chooses and pays for the plan.
- PostgreSQL gives row-level security, so one café can never read another café's rows even if API code has a bug. It also gives transactional DDL (a failed migration leaves nothing half-done) and strict types and CHECK constraints that match the hub's STRICT SQLite tables.
- Fallback if only shared hosting is possible: MySQL 8 can host the same tables, but has no row-level security. A MySQL dialect would be added to the same generator. Not built.

## What is shared

| Piece | File | Used by |
|---|---|---|
| Table definition (columns, types, checks, keys, indexes) | `lib/src/schema.dart` | hub migration v2, cloud SQL |
| Hub SQL (review copy) | `db/sqlite/hub_v2_domain.sql`, `hub_v3_staff_rbac.sql` (generated) | hub |
| Cloud SQL | `db/postgres/0001_bula_cloud.sql`, `0002_staff_rbac.sql` (generated) | cloud |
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

## Staff, devices and permissions (domain schema v2)

Added 2026-12-20 (hub migration v3, cloud `0002_staff_rbac.sql`). Before this, staff and devices lived only in the hub's journal, so they were not in the database. Now they are events like everything else and appear in both copies:

| Table | Holds | Notable rules |
|---|---|---|
| `staff_member` | name, active | genesis staff are written at hub setup; `staff.enroll` adds staff (with no roles); `staff.update` renames or deactivates; you cannot deactivate yourself; an inactive member is refused every command |
| `staff_role` | one row per staff member and role (owner, manager, cashier, waiter, kitchen), `granted` true/false | set by `staff.set_roles`; unique (staff, role) |
| `staff_delegation` | one row per staff member and permission, `granted` | extra single permissions on top of roles |
| `device` | label, role (pos, kitchen, paymentPhone, …), revoked | `device.revoke`; revoked devices are refused |
| `rbac_grant` | role × permission → `allow` or `own` (only their own tables/orders) | reference table, the same for every café, generated from `rbacMatrix` in `authz.dart`; the API role cannot change it |
| `device_ceiling` | device role × permission it may ever do | reference table from `deviceCeiling` in `authz.dart` |

The rules themselves stay in Dart (`authz.dart`), so the hub and the cloud decide the same way; the two reference tables are a readable copy for reports and pgAdmin, and a test fails if they drift from the code.

Not in the database, on purpose:

- **PINs.** Staff PIN verifiers stay on the hub only (BULA-105), never synced to the cloud.
- **Web sign-in accounts** (owner email/phone, password, two-step code) come with the cloud API (BULA-403). They will link to `staff_member`.
- **The audit log** (who tried what, allowed or refused) is in the hub journal; its cloud table comes with the cloud API.

Money columns are integer santim in both databases (`INTEGER` / `BIGINT`, `CHECK >= 0`). There is no NUMERIC, REAL or FLOAT anywhere; a test enforces this.

Representation differences, handled by the writer:

- Booleans are `0/1` in SQLite and `BOOLEAN` in PostgreSQL.
- Times are ISO-8601 UTC text in SQLite (a CHECK requires the `Z`) and `TIMESTAMPTZ` in PostgreSQL.

## Orders and bills (domain schema v3)

Added 2026-12-20 (hub migration v4, cloud `0003_kitchen_bills.sql`, D-34). A column added to an older table is declared with `Col(since: 3)`: it must be nullable and have no foreign key, it is added with `ALTER TABLE … ADD COLUMN`, and it comes after the sync columns. A test migrates a database step by step from v1 and checks it equals a fresh v4 database.

| Table | Added | Notable rules |
|---|---|---|
| `customer_order` | `started_by/at`, `ready_at`, `cancelled_by/at`, `cancel_reason`, `entered_late_at` | the kitchen may cancel (refuse) only a submitted order, with a reason; `entered_late_at` set when the order carries a paper time |
| `payment` | `entered_late_at` | paper time at most 48 h back |
| `bill_adjustment` (new) | visit, kind (`line_void`, `discount`), order, line, qty, `amount_santim`, reason, status (`pending`, `approved`, `rejected`), requested by/at, decided by/at | amount > 0; a line void names its order, line and qty, a discount names none; pending ⇔ not decided; never below what is paid or pending; four eyes |


## Cloud-only tables (cloud API, W1)

Added 2026-12-21 by `apps/cloud` (migration `cloud_0001_web_auth`, recorded in `cloud_migration` with its SHA-256). They are never on the hub and never synced. Sign-in and hub requests read them before the café is known, so they have no row-level security; the API role gets only what it needs.

| Table | Holds | API role may |
|---|---|---|
| `web_account` | owner/manager web sign-in: login (lowercase email or phone), name, role, PBKDF2 hash, failed tries, locked until, disabled; `staff_id` links to `staff_member` | read; change only the lockout columns |
| `web_session` | SHA-256 of the session token, account, expiry (12 h) | read, add, delete |
| `hub_credential` | the hub that may upload for a branch: SHA-256 of its token, revoked | read |
| `cloud_migration` | applied migrations and their SHA-256 | read |

Accounts and hub tokens are created by the operator (`apps/cloud/bin/admin.dart`) until the sign-up and pairing screens exist. PINs stay on the hub (D-29).

W3 (2026-12-21) adds no tables. The owner dashboard reads the synced entity states (`sync_entity`) of the day's orders, payments and adjustments, joined to the business tables to pick them by branch and date, and runs hub_core's `dayReport` on them, the same function the hub runs on its own entities. So the dashboard's numbers equal the hub's (tested for four days of a made-up café).

W2 (migration `cloud_0002_subscriptions`, 2026-12-21) adds Bula's own business with cafés: subscriptions and account deletion. Also cloud-only, also without row-level security (the payer is not signed in, and operators work across cafés).

| Table | Holds | API role may |
|---|---|---|
| `operator_account`, `operator_session` | Bula staff sign-in for `/admin` (admin or viewer), same rules as `web_account` | accounts: read, change only the lockout columns; sessions: read, add, delete |
| `cloud_setting` | receiver name and number, receipt age limit | read, add, change |
| `sub_plan` | plans: months and price in santim; one active plan per price | read, add, change |
| `sub_payment` | one row per telebirr transaction number (unique): status, plan, amount, paid at, reason, tries, who decided. SHA-256 of the status-link token and of the code. Never the SMS, the payer's name or the balance | read, add, change |
| `activation_code` | SHA-256 of each code, months, from a payment or an operator, used by which café and when, cancelled | read, add, change |
| `tenant_subscription` | paid until, per café | read, add, change |
| `deletion_request` | contact, café name, reason, status. When closed the contact is masked and the reason removed; deleted 90 days after closing | read, add, change, delete |

Migration `cloud_0003_accounts` (2026-12-21) lets owners and operators manage accounts from the web (`/owner/team`, `/admin/team`).

- Both account tables gain `must_change_password` (set for an account made or reset by someone else, until they choose their own password), `last_login_at` and `created_by` (the name of who added it).
- `web_account` gets row-level security for writes: anyone may read (sign-in looks up a login before the café is known), but adding, changing and deleting work only on rows of the café the transaction is set to (`bula.tenant_id`). It is not forced, so the tables' owner (`admin.dart`) still works across cafés.
- The API role may now add and delete accounts and change only: name, role, staff link (café accounts), password hash, turned off, must-change, and the sign-in columns. Never the login or the café.

## Commands (hub)

| Command | Event | Permission (RBAC doc) |
|---|---|---|
| `menu_category.set`, `menu_item.set`, `dining_table.set` | same name | editMenuPrices (owner, manager) |
| `tax_setting.set` | `tax_setting.set` | paymentAccountSettings (owner only) |
| `visit.open` / `visit.close` | `visit.opened` / `visit.closed` | createOrder (waiter: own) / takePayment |
| `visit.request_bill` | `visit.bill_requested` | viewEditSession (waiter: own visit) |
| `order.place` | `order.placed` | createOrder (waiter: own) |
| `order.mark_ready`, `order.report_issue` | `order.line_ready`, `order.line_issue` | kitchenPrep |
| `order.serve` | `order.served` | confirmServed (waiter: own orders only) |
| `payment.record` / `payment.void` | `payment.recorded` / `payment.voided` | takePayment / approveRefundVoid |
| `order.start` / `order.reject` | `order.started` / `order.rejected` | kitchenPrep |
| `adjustment.request` | `adjustment.requested` | viewEditSession (waiter: own) |
| `adjustment.decide` | `adjustment.decided` | approveRefundVoid, not on your own request |

A visit closes only when every order is served or cancelled, no adjustment is pending, and the recorded payments equal the total due (orders minus approved adjustments). Tips are kept apart from the amount.

The kitchen stream gets orders with every `*_santim` field removed, at any depth (line prices too).

## Devices following the hub (app ↔ hub wiring, stage 1)

A staff device loads `GET /v1/snapshot` (its business state as of a hub `seq`), then follows `/v1/stream?after_seq=<seq>`. Both are scoped the same way: counter devices see every business entity, the kitchen sees orders only and never a `*_santim` field, the payment phone sees nothing. `HubMirror` (hub_core) applies the streamed events with the same `projectEntity` rule as the hub and the cloud, so a device's copy equals a fresh snapshot (tested after a full café day, from the start and from the middle). `HubLink` keeps one device connected over the pinned TLS link: snapshot once, follow the stream, reconnect with backoff and catch up from the last event, load a new snapshot when the hub asks (`resnapshot`) or another hub writer took over, and stop for good when the device is unknown or revoked. Commands still go through `LanClient.send` (same command id on every retry).

Stage 2a: `apps/prototype/lib/hub/` holds `HubRestaurantStore`, the screens' `RestaurantRepository` on hub data, through a `HubPort` (`LocalHubPort`: the hub in the same process, for the hub phone and tests). `visit.open` takes an optional `guests` (1..50), and `visit.request_bill` marks the bill asked for; both live in the visit's state only, not in table columns (staff display, not bookkeeping).

Stage 2b (hub mode on one phone): a build with `--dart-define=BULA_DEMO=false` on Android runs the café hub inside the app. First start: the owner creates the café (name, PIN, unlock phrase); the app makes an encrypted SQLite hub in its private storage with the owner and this phone as genesis records, then setup writes tax (`tax_setting.set`), tables (`dining_table.set`) and the menu (`menu_category.set`, `menu_item.set`) in the owner's name. After a restart the owner types the unlock phrase (D-16, D-43). Files: `hub.db` (encrypted), `unlock.json` (salt, rounds, check value; written last, so a half-finished create is started again), `cafe.json` (ids, name, area), `pins.json` (PIN checks under the database key; PINs never go to the hub, D-42). Every refused change is shown on screen with the hub's reason. Other phones over Wi-Fi are stage 3.

Stage 3 (other phones over Wi-Fi, D-44): the hub phone serves `LanServer` on port 8443 with its own certificate (`HubCert.java`). The owner adds a person and gets a 12-character code; the new phone calls `POST /v1/join` (no token) with a proof bound to the hub's certificate, gets a device token and pins the certificate. A phone already joined redeems a code for another person with its token. Files on a staff phone: `link.json` (address, pin, ids, token) and `pins.json` (PBKDF2). A staff phone's screens use `RemoteHubPort`: a command is decided locally with the same `decideDomain` rule and shown at once, then sent to the hub in order; if the hub refuses, the guess is dropped and the reason shown. Without the hub, changes are refused, not queued (no offline copy yet). The status strip shows hub, hub alone, connected, connecting, not reachable or removed.

Stage 4 (on the A36): checked with a test build whose hub listens on the phone itself only (`BULA_HUB_LOOPBACK=true`), reached from the laptop over USB. Android needs the INTERNET permission for any socket, so it is in the main manifest.

Known limit: the snapshot carries every business entity the hub holds, closed visits included. Fine for a pilot; before a café has months of history it should send only open visits and recent days.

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

Transport (2026-12-21): the hub sends batches to `POST /api/hub/sync` on the cloud API with its own token; the server looks up the token, sets the café for the transaction and runs `CloudIngest`. See `apps/cloud/README.md`.

**The hub's uploader** (`packages/hub_core/lib/src/uploader.dart`, Phase 2, 2026-12-22):

- **Incremental.** It sends only unacknowledged outbox events, oldest first, at most 200 events or 512 KB per request. Nothing is re-sent "just in case".
- **Compressed.** The body is gzip (`Content-Encoding: gzip`). The cloud unpacks at most 4 MB and refuses anything else (415) or broken gzip (400).
- **Acknowledgement.** An event is marked sent only when the cloud answers `accepted` with a `received_seq` covering it. A lost answer means the same events go again; the cloud skips the ones it holds.
- **Retry.** Network errors, timeouts, 5xx and unexpected answers wait 2 s, 4 s, 8 s … up to 5 minutes, plus up to 25% jitter. A 413 halves the batch.
- **Reconciliation.** `gap` (the cloud holds less) re-queues everything after the cloud's `received_seq`. When nothing is waiting, the hub sends an empty batch at most every 15 minutes to learn the cloud's position, so a cloud restored from an older backup is refilled even on a quiet day.
- **Stops for a person** on `conflict`, `staleWriter`, an unknown branch or a refused token. Events stay in the outbox.
- **Schedule.** Every minute, and 5 s after a commit (`nudge`).
- **Not yet wired** into a running hub app: the hub's Android app is still the spike. The library, the server side and the tests are done.

Tested in `packages/hub_core/test/uploader_test.dart` (11 tests, fake cloud) and `apps/cloud/test/uploader_test.dart` (5 tests: real hub, HTTP, PostgreSQL). The second includes a real `pg_dump` backup, a restore into a new database, and the hub refilling it. Measured with `packages/hub_core/tool/sync_bench.dart`: a café day of 150 orders (1,200 events, about 8 per order) is 662 requests and about 395 KB on the wire, against about 4.9 MB for re-sending a 2-day window every 5 minutes (12 times less). gzip alone makes the event data 2–4 times smaller.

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
- Staff and RBAC (2026-12-20): enrol, grant roles, deactivate, inactive staff refused; staff, role, device and RBAC rows checked in SQLite; the reference tables match the Dart matrix; sync and PostgreSQL parity cover the new tables.
- Phase 2 (2026-12-20): `test/phase2_test.dart`, 11 tests on both stores: kitchen times, refuse, line void with approval, four eyes with a delegated manager, never below paid, split bill, prepaid then added order, late entry, receipt, restart. hub_core 129 pass on the journal, 127 + 2 skipped on SQLite.
- `scripts/check.ps1`: all passed 2026-12-20 (hub_core 106 on the journal, 104 + 2 skipped on SQLite, both including the PostgreSQL tests; prototype 27; staff 1).

## Local PostgreSQL (development laptop)

- PostgreSQL 17 with pgAdmin 4 (EDB installer from winget's `PostgreSQL.PostgreSQL.17` entry, SHA-256 checked). It listens on **localhost only**, port 5432.
- The credentials are in `.env.postgres-dev` at the repo root. The file is ignored by Git and its values are never written into docs or chat. pgAdmin 4: add a server with host `localhost`, port `5432`, user `postgres` and the `PGPASSWORD` from that file.
- `test/postgres_test.dart` runs when that file and `psql` exist; otherwise it skips. In a throwaway database `bula_test` it:
  - applies `db/postgres/0001_bula_cloud.sql` and `0002_staff_rbac.sql`;
  - creates the non-owner role `bula_api` (no superuser, no RLS bypass);
  - runs the cloud ingest through psql;
  - compares every business table with the hub's SQLite rows;
  - checks row-level security across two tenants;
  - checks that PostgreSQL's own constraints refuse bad money and states.
- The cloud ingest is async (`SyncDb` returns futures), as a real PostgreSQL driver is.
- `dart run tool/pg_seed_dev.dart` (from `packages/hub_core`) rebuilds the browsable database `bula_dev`:
  - the cloud schema (20 tables);
  - two demo tenants;
  - the demo staff (Selamawit Haile owner, Dawit Tesfaye manager, Meron Girma cashier, Abebe Kebede and Hirut Alemu waiters, Tigist Bekele kitchen), three devices and the permission matrix;
  - one demo café's day, run on a real hub and synced through the cloud ingest. One visit is closed and paid. Another is open, with its order in the kitchen and partly paid in cash.

## Not yet proven

- **Not yet on a Zergaw server.** Tested on PostgreSQL 17.12 on this laptop. The server setup (TLS, backups, roles, firewall) is part of BULA-403/503.
- Cloud API and transport: the HTTPS endpoint, hub authentication and the hub-side upload loop. The cloud API language is open: see D-26.
- The prototype app still uses its in-memory demo store. Stage 1 of the wiring is done (below); the screens move to it in stage 2.
- Stock, expenses, tip payouts, SMS payment matching and reports tables come in later schema versions.
- Key custody for the encrypted hub database (BULA-105/402).
