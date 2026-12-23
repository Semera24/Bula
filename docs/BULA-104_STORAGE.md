# BULA-104: hub storage on SQLite (Gate B, first slice)

Status: **built and tested on Windows (desktop hub code path).** It has not yet been tried on Android: the spike app still uses the JSON journal (see §6). Date: 2026-12-19.

## 1. Choice

| Option | Decision | Why |
|---|---|---|
| `package:sqlite3` 3.9.3 (FFI, synchronous) | **Chosen** | Pure Dart. Works in hub_core, which must not import Flutter. No code generation. Bundles its own SQLite through a Dart build hook, so behaviour does not depend on each phone's system SQLite. |
| SQLite3MultipleCiphers build (`hooks: user_defines: sqlite3: source: sqlite3mc`) | **Chosen** | Encrypts the database (ChaCha20-Poly1305 by default). MIT licence, no OpenSSL. SQLite 3.54.1 / Multiple Ciphers 2.7.1 confirmed at run time. |
| Drift (the backlog's original plan) | Not now | Needs build_runner code generation, a large download on this connection, and another layer. Plain SQL with versioned migrations covers v1. It can be revisited when the schema grows (menu, tables, bills). |
| `sqlite3_flutter_libs` / `sqlcipher_flutter_libs` | No | End-of-life; replaced by the build hook. |

**Downloads:**
- about 1–2 MB of Dart packages;
- the hook's native binary for each target, from the package's GitHub release, checked against SHA-256 hashes shipped in the package:
  - Windows x64 DLL: 2.2 MB;
  - Android: 2.2–2.4 MB per ABI, fetched when an Android app that depends on hub_core is next built.

The library can silently fall back to the system SQLite. To catch that, the store refuses to open unless `PRAGMA cipher` answers.

## 2. Design

`HubStore` (`lib/src/store.dart`) is the hub's only storage interface: `load` returns all committed records, `append` makes one record durable, and `close`. It has two implementations:

- `JournalHubStore`: the BULA-102 JSON-lines journal. Spike only.
- `SqliteHubStore` (`lib/src/sqlite_store.dart`): BULA-104.

The hub's validation, permission and idempotency logic is unchanged and runs the same on both stores.

### Schema v1 (`PRAGMA user_version = 1`)

| Table | Holds |
|---|---|
| `hub_meta` | hub id, tenant, branch, writer generation (one row) |
| `genesis_device`, `genesis_actor` | devices and staff at creation; later changes are events |
| `event` | append-only events (`seq` primary key, unique `(entity_id, revision)`), with `synced_at` acting as the cloud outbox |
| `command` | idempotency: command id → binding hash, stored result, seq |
| `entity` | current state per entity (projection) |
| `audit` | permission denials: actor, device, action, permission, outcome, reason. No payloads. |
| `boot` | each time the hub starts serving |

Money stays integer santim inside event data. `totalOrderSantim()` sums it with SQL integers.

### Schema v2 (`PRAGMA user_version = 2`): business tables

The menu, table, tax, visit, order, order line and payment tables, generated from `lib/src/schema.dart`. The cloud gets the same tables. They are written in the same transaction as the event, and on open they are checked row by row against a replay of the events. See `docs/DATABASE_AND_SYNC.md`.

### Schema v5 (stage 3): paired phones and the hub's own secrets

`paired_device` holds phones that joined over Wi-Fi (id, label, role, café, the hash of the device token, revoked). It is kept outside `event`: the `device.paired` event carries label and role only, so the token hash never reaches a snapshot, the stream or the cloud. The journal record kind is `device`; on open, paired phones are loaded after the boots and before the commands. `local_secret` holds the hub phone's TLS certificate and key (`secret` / `putSecret`), inside the encrypted file. See D-44.

### Guarantees

- **One transaction per command.** The event, the idempotency row and the projection commit together or not at all. Tested by forcing a failing insert: nothing partial remains.
- **Durable on return.** WAL with `synchronous = FULL`.
- **Checked on every open:**
  - `PRAGMA quick_check`;
  - migrations;
  - events must run 1..n with no gaps, each with its command row;
  - the `entity` table must equal a replay of the events, using the same `projectEntity` rule the hub uses in memory.

  A damaged or edited database is refused (`StoreException`), never trusted.
- **Migrations:**
  - append-only list (`hubMigrations`);
  - each step runs in one transaction, and a failing step rolls back;
  - a database newer than the app is refused, never downgraded.
- **Encryption:**
  - `SqliteHubStore.open(path, key: 32 bytes)` encrypts the whole file;
  - a wrong key or a missing key is refused;
  - without a key the file is plain SQLite: development and tests only.
  - **Key custody is not built:** owner unlock after boot, a recovery key that wraps the database key, Android Keystore. That is BULA-105/402, under decision D-16: the owner unlocks after a reboot, and encryption is not weakened to start unattended.
  - Interim (D-43, stage 2b): the staff app derives the key from the owner's unlock phrase (`storeKeyFromPhrase`, PBKDF2-HMAC-SHA-256) and keeps only its salt and a check value. The app's own `pubspec.yaml` repeats the `sqlite3: source: sqlite3mc` hook option, because Flutter reads hook options from the app only; without it the app loads plain SQLite and the store refuses to open.

## 3. Tests (`packages/hub_core`)

| Command | Result (2026-12-19) |
|---|---|
| `dart analyze --fatal-infos` | No issues found |
| `dart test` (journal store) | 67 passed |
| `HUB_STORE=sqlite dart test` (every hub, permission and LAN suite on SQLite) | 65 passed, 2 skipped (they read the JSON journal file; SQLite equivalents exist) |
| `scripts/check.ps1` | ALL CHECKS PASSED (it now also runs the SQLite pass and the prototype) |

`test/sqlite_store_test.dart` (13 tests):
- replay 100× = 1 event and 1 command row, before and after reopen;
- stale revision refused, nothing written;
- state, totals and projection survive reopen; the submitter is kept on status changes;
- a failing commit leaves no partial rows;
- an edited projection, or a deleted event, is refused on open;
- migrations: fresh database at v1; v99 refused; a v2 step applies and keeps data; a broken step rolls back to v1;
- encryption:
  - the header is not `SQLite format 3`;
  - no plaintext dish names or user ids in the file;
  - a wrong key or no key is refused;
  - the right key reopens;
- audit rows hold no payload values or secrets;
- the outbox lists unsynced events and marks them synced;
- **killed process:** three rounds of a child hub process committing orders, killed without warning (`TerminateProcess`) after at least 200 acknowledgements. Every acknowledged seq is present, integrity is `ok`, and the totals match.

**What the kill test does not cover:** power loss or OS crash (needs a real device pull-the-plug test), full storage, and slow flash. These are planned with the device tests.

## 4. Not in this slice (next BULA-104 / 105 steps)

- Domain tables from the backlog line: menu, dining tables and visits, bills and payments, tax snapshots.
- A move from "replay everything on open" to snapshots once event counts grow (measure first).
- A recovery/backup snapshot through the SQLite backup API (BULA-402).
- Key custody (above).

## 5. Behaviour changes

- `Hub.open` takes `store:` (SQLite) or `journalPath:` (spike journal), exactly one of them.
- Entity projection rules are now one function, `projectEntity`, shared by memory and SQL.

## 6. Android

`tools/spikes/hub_lan/app` depends on hub_core, so its `pubspec.lock` now includes `sqlite3`. The next build of that app will run the hook and download the Android binaries (about 2.2–2.4 MB per ABI). Moving the spike app, and then the staff app, onto `SqliteHubStore` and re-running the BULA-102b crash, reboot and soak tests on the A36 is the next device step. D-17 requires the fault-injection tests to be repeated after SQLite replaces the journal.
