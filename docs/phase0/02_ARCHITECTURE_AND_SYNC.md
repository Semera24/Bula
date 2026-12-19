# Bula Phase 0 — Architecture, local hub and sync protocol

Status: PROPOSAL for owner approval. Nothing here is implemented. Items marked
**SPIKE** must be proven on real hardware before the design is frozen.

## 1. System overview

```
                         INTERNET (may be down)
   Customer phone ──HTTPS──►  CLOUD (Laravel API + PostgreSQL + Vue)
   Owner browser  ──HTTPS──►   - public menu, guest relay, owner read model,
                               - provider admin, entitlement signing
                                    ▲
                                    │ outbound HTTPS from hub only
                                    │ (hub dials out; no open port at the café)
   ─────────────────────────── café router (staff Wi-Fi, guest Wi-Fi isolated) ──
                                    │
            ┌───────────────── LOBBY TABLET = HUB ──────────────────┐
            │  Bula staff app (Flutter)                              │
            │   ├─ hub core (pure Dart): command handler, SQLite,    │
            │   │   outbox, event log, LAN server (HTTPS + WebSocket)│
            │   └─ lobby UI (waiter / cashier / manager by PIN)      │
            └──────────────▲───────────────────────▲─────────────────┘
                 LAN TLS + WS (pinned)    LAN TLS + WS (pinned)
                           │                       │
                 KITCHEN TABLET             PAYMENT PHONE (SMS build)
                 Bula app, kitchen mode     Bula app, payment-phone mode
                 (thin client)              Kotlin SMS receiver → structured
                                            payment events → hub
```

Three code bases:

| Part | Tech | Runs on |
|---|---|---|
| `apps/staff` | Flutter 3.50 / Dart 3.14 + Kotlin (SMS, TTS, kiosk) | lobby hub, kitchen, payment phone, (later) waiter phones |
| `packages/hub_core` | **pure Dart, no Flutter imports** | inside the Android app **and** as `dart compile exe` on a PC (fallback hub) |
| `services/api` + `apps/web` | Laravel 12/13 (PHP 8.4) + PostgreSQL + Vue 3 (Vite) | cloud VPS |

The single most important decision: **hub logic is a pure-Dart package.** The same
tested code can run on the Android lobby tablet or, if Android proves unreliable
as a server, as a Windows/Linux executable on a cheap PC — no rewrite. This is the
fallback the spec requires, built in from day one.

## 2. Local authority (the hub)

- One writer per branch: the hub. Every financial and operational record is
  committed in the hub's SQLite (via `sqlite3` / Drift) in one transaction that
  also appends to `outbox_events`.
- Kitchen and payment phone are **thin clients**: they hold a read cache and a
  small queue of *pending commands* with stable IDs. They never decide state.
- The lobby UI on the hub device talks to hub core in-process (no network hop), so
  **the lobby keeps working even if Wi-Fi itself dies**. Only cross-device features
  (kitchen, payment phone) need the LAN.

### 2.1 Keeping the Android hub alive (SPIKE A)

Known Android facts (verify on the exact tablet model):
- A server socket lives only as long as the app process.
- Android kills background processes; a visible foreground Activity is safest.
- Foreground services need a declared type. For a direct-download APK (like Weraje
  Ale) `specialUse` is acceptable; on Google Play it needs justification. A
  `dataSync` service is time-limited on Android 15+ and is **not** suitable.

Proposed measures (all must be shown working in Spike A):
1. Lobby tablet stays plugged in, app kept in front; "hub mode" uses screen pinning
   (no device-owner provisioning needed) and `FLAG_KEEP_SCREEN_ON` with dim screen.
2. A `specialUse` foreground service owns the hub isolate, with a partial WakeLock
   and Wi-Fi lock only while charging.
3. Start on boot (`RECEIVE_BOOT_COMPLETED`) → service → server back in < 30 s.
4. Ask the owner to exempt Bula from battery optimisation; show a red readiness
   card while any of: battery optimisation on, not charging, Wi-Fi off, no
   local-network permission.
5. SQLite WAL mode, `synchronous=FULL` for financial tables; a crash loses no
   committed command.

**Android 17 local network permission.** Apps targeting API 37+ need the runtime
`ACCESS_LOCAL_NETWORK` grant (blocked by default); legacy targets get a temporary
implicit grant; connections to IPs resolved through `NsdManager` do not need it
([developer.android.com/privacy/local-network-permission](https://developer.android.com/privacy/local-network-permission)).
**Rev 1 (review correction 1):** the official page also covers *accepting
incoming* TCP connections, so the **hub needs the grant too**, not only clients.
Plan: hub and every client request `ACCESS_LOCAL_NETWORK` at setup with an
explanation screen once the app targets API 37; clients discover the hub through
NSD (mDNS `_bula._tcp`). Tests required for both hub and client: grant, denial
(app shows a blocking "Local network permission needed" card, never a silent
failure) and revocation while running (Settings → revoke → server/client detect
and show the card). The `am compat disable RESTRICT_LOCAL_NETWORK` flag is a
debugging aid only and is **not** evidence of production compatibility.
Targeting API 37 needs SDK platform 37 (not installed) — download only after
owner approval; until then spikes target API 36 and the API 37 gate stays pending.

### 2.2 Fallback hub (if Spike A fails)

Same `hub_core` compiled with `dart compile exe` on an always-on Windows mini-PC or
spare laptop on the same router, started as a Windows service (NSSM-style wrapper
or Task Scheduler at boot — decide at approval). The lobby tablet then becomes a
client like the kitchen. No hardware is bought without owner approval.

Decision rule: Android hub is accepted if, over a 2-hour soak with screen pinned
and charging, it survives screen lock/unlock, 3 forced reboots, Wi-Fi drop/return
and app update, with 0 lost committed commands and LAN p95 < 2 s.

### 2.3 When things fail

| Failure | Lobby | Kitchen | Payment phone | Customer web | Owner web |
|---|---|---|---|---|---|
| Internet down | full operation | full operation (LAN) | SMS still arrive (cellular), sent to hub over LAN | "Restaurant is offline — please order with your waiter" within ≤ 10 s; menu still browsable | shows data up to "last sync HH:MM", banner |
| Wi-Fi / router down | full local operation on hub device | red DISCONNECTED banner + last update time; no new tickets; paper tickets | events queued on phone, delivered later | offline message | last sync |
| Hub device dead | — | DISCONNECTED; paper | queued | offline message | last sync |
| Cloud down | full operation | full | full | unavailable (cloud hosts it) | unavailable |

**Kitchen with WAN down:** nothing in the kitchen path touches the internet. Order
→ hub commit → WebSocket push to kitchen → kitchen ACKs receipt → item status
commands back to hub. Internet is only for cloud sync.

**No automatic failover.** Kitchen never promotes itself to hub (that would create
two writers and duplicate bills). Hub replacement is a deliberate, PIN-protected
"restore hub from backup" that bumps the *writer generation*; the cloud then
rejects events from the old generation.

**Paper contingency:** printable one-page "outage sheet" (table, items, waiter,
time); after recovery staff enter the sheet with `entered_late=true` and the paper
number.

## 3. Pairing and LAN security

1. Hub creates a long-lived key pair and a self-signed TLS certificate at first
   setup; stores private key in Android Keystore (or DPAPI on the PC fallback).
2. Manager taps **Add device** on hub → hub shows a QR containing
   `{hub_id, lan_addresses, port, cert_sha256, pairing_code(one-time, 5 min), role}`.
3. New device scans → connects with TLS **pinned to `cert_sha256`** (not system CA)
   → sends pairing code + its own generated public key + device info.
4. Hub registers `devices` row (role-limited: kitchen / payment_phone / pos) and
   returns a device ID. Every later request is authenticated by a signed challenge
   (Ed25519 over `nonce|timestamp|device_id`) bound to the TLS session, giving a
   short-lived session token.
5. Revoke = mark device revoked on hub; next request rejected; cloud is told too.
6. Staff PIN is separate: device auth proves the tablet, PIN proves the person.
   PINs hashed with Argon2id (or scrypt if Argon2 package unsuitable), throttled
   (5 tries → 1 min, growing), auto-lock after inactivity (default 90 s on lobby).

Guest Wi-Fi must be isolated from staff Wi-Fi; hub port is never forwarded to the
internet. Setup checklist will include a router test.

## 4. Command / event contract (LAN and cloud share it)

All messages are JSON over HTTPS (commands) and WebSocket (push). Contract lives
in `shared/contracts` (JSON Schema), generated into Dart and PHP DTOs; contract
tests run on both sides.

### 4.1 Command envelope (client → hub)

```json
{
  "v": 1,
  "command_id": "uuid-v7 (client-generated, idempotency key)",
  "tenant_id": "uuid", "branch_id": "uuid",
  "device_id": "uuid", "actor_user_id": "uuid",
  "type": "order.submit",
  "entity_id": "uuid", "expected_revision": 3,
  "issued_at_device": "2026-12-19T10:15:02Z",
  "payload": { }
}
```

Hub processing, all inside ONE SQLite transaction:
1. Verify device authenticated and active, actor PIN session valid, role
   permission for the command type, tenant/branch scope. **This happens before
   any idempotency lookup** (rev 1, correction 2), so a revoked device or a
   wrong-tenant caller never receives a cached result.
2. If `command_id` exists in `command_results`: it is bound to the original
   `(device_id, actor_user_id, tenant_id, branch_id, type, payload_sha256)`.
   Same binding → return the stored result (`duplicate`; 100 resends = 1 effect).
   Different binding → `409 idempotency_conflict`, nothing returned from the
   original result.
3. Verify `expected_revision` equals current; else `409 STALE` + fresh entity.
4. Validate business rules (session open, item available, allocation ≤ payment …).
5. Write domain rows, bump revision, append `events` (hub sequence `seq`), write
   `outbox_events`, store `command_results`.
6. Commit → reply `{status: "ok", seq, entity, server_time}` → broadcast event.

Result codes: `ok`, `duplicate` (with original result), `stale`, `forbidden`,
`invalid`, `conflict_state`, `device_revoked`.

### 4.2 Event stream (hub → clients)

WebSocket `wss://hub/v1/stream?after_seq=N`. Each event: `{seq, type, entity_id,
revision, at, data}`. Client stores `last_seq`; on reconnect asks for
`after_seq=last_seq`; if the gap is too old the hub tells it to re-snapshot.
Kitchen sends `ticket.received` ACK per ticket so the lobby can show
"kitchen has it" vs "sent, not yet received".

### 4.3 Main command types (V1)

`session.open`, `session.assign_waiter`, `session.request_bill`, `session.close`,
`session.reopen`(manager) · `order.submit`, `order.cancel_line`(before accept) ·
`kitchen.ticket_received`, `kitchen.item_status`{accepted|preparing|ready|rejected|returned + reason},
`order.item_served` · `bill.adjust`(approval) · `payment.record_manual`,
`payment.ingest_sms`, `payment.allocate`, `payment.mark_tip`, `payment.mark_change`,
`payment.reverse` · `tip.reattribute`, `tip.settle` · `shift.open`, `cash.movement`,
`shift.count_close` · `supply.purchase_record`, `supply.receive`, `expense.record`,
`waste.record` · `menu.*`, `table.*`, `staff.*`, `device.*` (owner/manager).

### 4.4 Hub ↔ cloud sync

- Hub dials out: `POST /api/sync/push` with a batch of outbox events
  `{hub_id, writer_generation, from_seq, to_seq, events[]}`. Cloud upserts by
  `(hub_id, seq)`, stores checkpoint, replies `ack_seq`. Hub deletes nothing; it
  marks outbox rows acknowledged. Retries with exponential backoff (2 s → 5 min cap)
  + jitter.
- Cloud → hub: hub long-polls `GET /api/sync/inbox?wait=25` (works through NAT and
  any VPS; WebSocket upgrade via Laravel Reverb is a later optimisation). Inbox
  items: guest order requests, guest waiter/bill requests, owner commands
  (menu/price change, staff change), entitlement token. Each is signed by the cloud
  (Ed25519, key pinned in hub at enrollment) and has `expires_at`.
- Hub executes cloud items as ordinary commands (same validation), then reports
  `accepted` / `rejected(reason)` / `expired`. Cloud never edits financial rows.
- Cloud dashboard = projection built from events. Shows `last_sync_at`,
  `pending_count` and hub heartbeat age.
- Hub heartbeat every 15 s while online (`POST /api/sync/heartbeat`).

### 4.5 Guest QR order flow (cloud → local acknowledgement)

1. Waiter opens visit on hub → hub creates `table_session` + short code (e.g. 5
   chars from an unambiguous alphabet, ~28 bits with rate limiting) → syncs
   `{session_id, table_id, code_hash, expires_at}` to cloud.
2. Customer scans static table QR (`https://<domain>/r/<restaurant_slug>/t/<table_public_id>`)
   → menu (always available).
3. To order, customer types the code → cloud checks hash + rate limit (5/min per
   table and per IP) → issues guest token (signed, 3 h, bound to session).
4. Customer submits cart → cloud stores `guest_order_request` state `pending`,
   TTL **3 minutes**, shown to customer as "Sending to the restaurant…".
5. If hub heartbeat is older than 30 s, cloud **refuses immediately**: "The
   restaurant is offline right now. Please order with your waiter." Nothing queued.
6. Hub long-poll receives request → validates session open, token, prices
   (price changed or sold out → `needs_confirmation` back to customer) → commits
   order as normal → ACK. Cloud shows "Received by the restaurant".
7. If no ACK by TTL → `expired`; hub refuses any request with `expires_at` in the
   past even if it arrives late. No stale orders after reconnection.
8. Optional per-restaurant setting: guest orders need waiter tap "accept" before
   kitchen (default **off** = hub validation is the acceptance, per R03).

## 5. Time and money conventions

- Money: `int` santim everywhere (Dart `int`, PHP `int`, PostgreSQL `bigint`).
  Reuse Weraje `parseSantim/formatBirr` (tested).
- Quantities: integer milli-units (`qty_milli`), unit enum `kg|g|l|ml|piece`;
  conversions g↔kg, ml↔l only, exact.
- Time: hub time is authoritative (`committed_at` UTC). Device times kept only as
  `issued_at_device`. Display Africa/Addis_Ababa. Business day cut-off setting
  (default 04:00).
- IDs: UUID v7 (time-sortable). Human numbers per branch per business day:
  `B-20261219-0042` (bill), `R-…` (internal receipt), `T-…` (ticket).

## 6. Folder layout

```
Bula/
  apps/staff/            Flutter app (flavors: standard, sms) + android/ Kotlin
  apps/web/              Vue 3: customer menu (/r/...), owner (/owner), provider (/admin)
  packages/hub_core/     pure Dart: domain, commands, SQLite schema, LAN server
  packages/payment_parser/ copy of Weraje Ale parser (Dart) + rules JSON
  packages/contracts/    JSON Schemas + generated Dart; PHP DTOs generated into api
  services/api/          Laravel
  tools/                 spike scripts, fixture generators
  samples/synthetic/     synthetic SMS fixtures only (raw/ git-ignored)
  docs/  tests/e2e/
```

## 7. Proposed dependencies (for approval — none installed)

Flutter/Dart (already installed: Flutter 3.50.3, Dart 3.14.3, JDK 21, Android SDK
35/36, NDK 28.2, Gradle 9.5 cached):
`drift` + `sqlite3` (local DB), `shelf` + `shelf_web_socket` + `web_socket_channel`
(hub server/clients), `cryptography` (Ed25519, Argon2id), `uuid`, `intl`,
`mobile_scanner` (QR pairing), `qr_flutter`, `nsd` (mDNS discovery),
`flutter_secure_storage`. Kotlin: Android SDK only (receiver, TTS, foreground
service) — same no-extra-library approach as Weraje Ale.

To install later, with approval: PHP 8.4 + Composer + PostgreSQL 17 (local) —
or Docker Desktop instead of all three. Node 26 / npm 11 is present for Vue.

Exact package versions are chosen in BULA-101 against Flutter 3.50.3 and recorded.

---

## 8. Revision 1 — independent review corrections (19 Dec 2026)

These sections **replace** the earlier text where they conflict.

### 8.1 Guest order deadlines (replaces §4.5 steps 4–7; correction 3)

Two separate clocks:
- **Acceptance deadline** `accept_by` (created + 3 min): the hub must not start
  committing a guest request after `accept_by` (hub clock, with the cloud's
  `accept_by` carried in the signed item). Late arrivals → hub returns `expired`.
- **Acknowledgement timeout**: how long the cloud waits for the hub's answer
  before it changes what the customer sees. It does **not** decide the outcome.

Cloud request states: `pending` → `accepted` | `rejected` | `needs_confirmation`
| `expired_unprocessed` | `unknown_awaiting_hub`.
- Hub answer `accepted` / `rejected` / `expired` is final and wins.
- If `accept_by` passes with no hub answer, the cloud shows the customer
  **"We could not confirm your order. Please ask your waiter before ordering
  again."** — state `unknown_awaiting_hub`, *not* "expired", and **no resubmit
  button** for that cart (prevents duplicate orders).
- The hub records every guest request it handled in `guest_request_results`
  (request_id → accepted/rejected/expired + order_id) and pushes these in the
  normal outbox stream. When the link returns, the cloud reconciles: an
  `unknown_awaiting_hub` request becomes `accepted` (with order number) or
  `expired_unprocessed`. A committed order is never marked expired.
- The hub is idempotent per `guest_request_id` (UNIQUE on orders), so a
  re-delivered request returns the same result.
- The waiter's lobby view shows guest orders with a "QR" badge, so the waiter
  can tell the customer the order is in the kitchen even if the cloud has not
  heard back yet.

### 8.2 Writer generation and hub replacement (replaces §2.3 paragraph and §4.4 identity; correction 4)

- Event identity is `(hub_id, writer_generation, seq)`; `seq` restarts at 1 in a
  new generation. Outbox batches, cloud checkpoints and conflict checks all use
  the triple. Device sessions carry the generation they paired with.
- Cloud rejection of an old generation is a safety net only. It cannot stop two
  local writers while offline, so replacement is a procedure:
  1. **Deactivate / isolate the old hub**: if reachable, owner taps "Retire this
     hub" (it stops accepting commands, flushes outbox, marks itself read-only).
     If lost/broken, owner marks it retired in owner web; its device key is
     revoked.
  2. **New hub** restores the latest backup → gets `writer_generation + 1` and a
     **new TLS certificate and hub key**.
  3. **All clients must re-pair** (their pinned cert no longer matches), so a
     client can never talk to the old hub and the new hub at the same time.
  4. **Unsynchronised records** of the old generation (outbox not acknowledged
     by the cloud, and anything after the backup point) are listed in a
     reconciliation screen: imported as late entries with manager review, or
     marked lost with a reason. Never merged silently.
  5. If the old hub ever comes back online, the cloud and every re-paired
     client refuse it, and it shows "This hub was retired on <date>".

### 8.3 Role-scoped snapshots and streams (correction 10)

- The hub builds each stream per device role and actor permission: kitchen gets
  tickets/items only (no prices, totals, payments, tips, staff PIN or device
  data); POS-waiter gets own-table orders without payment detail; cashier gets
  bills and payments; nobody receives authentication material over the stream.
- Snapshots (initial load and resync) use the same filter as live events.
- Guest actors (cloud-relayed) can only: submit order lines for their bound
  session, request waiter/bill, mark "I have paid" (a note, not a payment).
  They can never act on payments, prices, other sessions or staff data.

### 8.4 Security verification across both hosts (correction 12)

Before freezing the hub decision, verify on Android **and** the desktop fallback:
key storage (Android Keystore / Windows DPAPI), pinned TLS with normal
verification replaced only by an exact-pin check (never "accept any
certificate"), encrypted database feasibility (SQLCipher or app-level encryption
— chosen in BULA-104), and an encrypted backup → restore → identical totals drill.

### 8.5 Repository and dependency rules (corrections 13–14)

- The GitHub repository is public. **No push** of code or anything sensitive
  until the owner confirms visibility; work is committed locally only.
- Dependency versions are verified by actually resolving them (`flutter pub get`)
  against Flutter 3.50.3 / Dart 3.14.3 and recorded in PROGRESS. Spike commands
  are recorded exactly as run. Downloading SDK platform 37 / an API 37 system
  image needs approval.

## 9. Revision 2 — BULA-102b hardening (19 Dec 2026)

Owner review #2 accepted these; the spike code in `tools/spikes/hub_lan/` and
`packages/hub_core` implements them. Evidence: `docs/spikes/BULA-102b_REPORT.md`.

### 9.1 Readiness (F-7)
- `Hub.open()` only replays the journal. It no longer writes a boot record.
- `LanServer.start()` binds, then fetches its own `/v1/health` over the real
  listener (TLS checked against the hub's own certificate pin), and only then
  calls `Hub.recordBoot()`. A bind failure (port busy, address not owned) or a
  failed self-check leaves **no** boot record and rethrows.
- `/v1/health` carries `ready`. Until ready, every authenticated route answers
  `503 not_ready`; clients retry with the same command id. `waitForHealth`
  waits for `ready:true`, not just any answer.

### 9.2 Android hub process and recovery (F-2)
- The hub foreground service runs in its own process (`android:process=":hub"`).
  A crash of the screen side no longer stops the server, and the reverse.
- **Root cause of F-2 (measured):** when a crash goes through Android's default
  handler, a second crash within about a minute makes Android hold the process
  (≈5 min, no visible dialog for a background process) and then not restart
  the service. Fix: the `:hub` uncaught-exception handler records the failure
  and ends its own process; Android then treats it as a dead process and
  `START_STICKY` restarts it (1 s, 4 s, 16 s back-off). Native (engine) crashes
  bypass this handler; the watchdogs below are the fallback for them.
- **Crash-loop guard (ours, not Android's):** 3 hub failures in 10 minutes
  (crash, unclean end, or Dart start failure such as a bind error) halt all
  automatic restarts. The hub posts a "Bula hub stopped" notification and the
  owner screen says why. Only the owner's **Restart hub** (or Start) clears it.
  A reboot/power cut is not counted as a failure.
- **UI watchdog:** while the owner screen is in front (lifecycle resumed), if
  the hub is enabled, not halted, and health fails 3 polls in a row (5 s
  apart), it starts the service again. Android allows this because an
  activity is visible; it refuses the same call from the background
  (`ForegroundServiceStartNotAllowedException`, measured).
- **Alarm watchdog:** every 3 min (longer in Doze) a receiver checks that the
  hub is serving and, if not, tries to start it. On Android 12+ this is only
  allowed with an exemption; an exact alarm is one, and exact alarms are
  denied by default on Android 14+ unless the owner grants "Alarms &
  reminders". Measured results per version are in the compatibility matrix.
- **Force-stop:** Android cancels the app's alarms and blocks every restart
  until a person opens the app. Nothing in Bula can recover from it, and Bula
  must never claim otherwise. Opening the owner screen recovers it (UI watchdog).

### 9.3 Power cut and first unlock (owner decision)
- The hub starts only after the owner unlocks the tablet once after a reboot
  (credential-encrypted storage). Direct Boot is **not** used: the financial
  journal stays in credential-encrypted storage. Accepted by the owner.
- Waiter and kitchen screens cannot tell "hub switched off" from "hub
  restarted and still locked", so their recovery text names both: check
  power, unlock the hub once with the owner PIN, check Wi-Fi, then open Bula
  on the hub and tap Restart hub. Orders already entered stay queued on the
  device and are retried with the same command id.

### 9.4 Android versions
- minSdk 26 (Android 8.0). compileSdk/targetSdk move to 37 only after the
  platform-37 SDK download is approved and the API 37 permission tests pass;
  until then they stay at Flutter's 36.
- ABIs: arm64-v8a, armeabi-v7a (32-bit ARM, common on low-cost Tecno/Infinix
  devices), x86_64 (emulator).
- Android 8–17 for waiter/kitchen clients (8/9 legacy). Android 12+ with
  current security updates recommended for the hub and the SMS receiver.
- Android 17-only permissions (`ACCESS_LOCAL_NETWORK`) are declared in the
  manifest (older Android ignores a permission it does not know) and
  requested at runtime only when the device runs Android 17+. Not yet
  implemented or tested: needs the platform-37 SDK (awaiting approval).
- Matrix and evidence: `docs/ANDROID_COMPATIBILITY_MATRIX.md`.

### 9.5 Fallback kept
The Windows/Linux desktop hub (`packages/hub_core/bin/hub.dart`) uses the same
`hub_core`, the same readiness rule and the same pinned TLS. It stays available.
