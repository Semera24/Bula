# Bula Phase 0 — Numbered backlog, verification spikes and test plan

Estimates are working days for one developer with Claude, ranges not promises.
"Prereq" = must be done first. Acceptance tests map to T01–T13 in
`docs/06_ROADMAP_AND_ACCEPTANCE.md`.

## A. Verification spikes (disposable code in `tools/spikes/`, deleted after)

Run only after approval. None installs anything or opens a public port.

**SPIKE-A — Android hub on LAN (1.5–2 d).** Rev 1: the commands actually used are in `tools/spikes/hub_lan/scripts/` and `docs/spikes/BULA-101_102_REPORT.md` §8; the block below is the original plan. Needs: 2 Android devices on the same
Wi-Fi (e.g. dev_api34 emulator + owner's A36 is NOT enough for real LAN; ideally
2 physical tablets/phones), router with internet unplugged.
```powershell
cd C:\Users\yonas\TheProject\Bula\tools\spikes\hub_lan
flutter create --org et.bula --platforms android spike_hub   # disposable
flutter build apk --debug
adb -s <HUB_SERIAL> install -r build\app\outputs\flutter-apk\app-debug.apk
adb -s <CLIENT_SERIAL> install -r build\app\outputs\flutter-apk\app-debug.apk
adb -s <HUB_SERIAL> shell dumpsys deviceidle force-idle      # Doze test
adb -s <HUB_SERIAL> reboot                                    # recovery test
adb -s <HUB_SERIAL> shell am compat disable RESTRICT_LOCAL_NETWORK et.bula.spike_hub   # only to compare behaviour
```
Measures: 500 commands client→hub, p50/p95 latency, lost/duplicated = 0, recovery
time after reboot, screen-off survival, behaviour with target SDK 36 vs 37.
Pass rule in `02_ARCHITECTURE_AND_SYNC.md §2.2`.

**SPIKE-B — cloud relay + ACK + deadlines (1–1.5 d).** Needs PHP 8.4/Composer/PostgreSQL 17
(D-04 chosen; install needs separate approval). Rev 1 networking (correction 11):
a physical phone cannot reach the PC's `127.0.0.1`. Options, choose at approval:
(a) **emulator only** — hub app in the emulator reaches the PC through the
emulator's host alias `10.0.2.2`, Laravel bound to `127.0.0.1`; (b) **physical
phone over USB** — `adb reverse tcp:8800 tcp:8800` so the phone's own
`127.0.0.1:8800` tunnels to the PC, still nothing on the LAN; (c) LAN test only
with the Windows firewall rule limited to the private network and the test
port, removed afterwards (needs explicit approval). Tests: accept deadline vs
ACK timeout, lost ACK → `unknown_awaiting_hub` → reconciled `accepted`, no
duplicate on resubmit.

**SPIKE-C — SMS receiver structured-only (1 d).** Owner's physical Android with a
SIM; controlled real payments of small amounts sent by the owner (owner decides
amounts). Checks: receiver fires with app closed, locked screen, after reboot,
with battery optimisation on; no body persisted (`adb shell run-as … sqlite3`
inspection on debug build); queue delivered to hub over LAN.
```powershell
adb -s <PHONE_SERIAL> logcat -s BulaSms:*      # ids/lengths only
```

## B. Implementation backlog

| ID | Task | Prereq | Est. | Acceptance |
|---|---|---|---|---|
| **Phase 1 — foundation** |||||
| BULA-101 | Monorepo skeleton (folders §02.6), CI script (`flutter analyze`, `dart test`, `flutter test`), .gitignore, lint rules incl. "no SMS body in logs" | approval | 1 d | CI green on empty skeleton |
| BULA-102 | SPIKE-A, decide hub = Android or PC | 101 | 2 d | pass rule met or fallback chosen, report with numbers |
| BULA-103 | Design tokens + 7 prototype screens (Figma-free, Flutter widget gallery + Vue page), Amharic font check, owner picks identity | 101 | 2 d | owner approves screenshots at 360 px / tablet |
| BULA-104 | hub_core: SQLite schema v1 (tenancy, users, devices, tables, menu), Drift migrations, command pipeline (idempotency, revision, events, outbox) | 102 | 3 d | unit tests: replay 100× = 1 effect; stale revision 409; migration test |
|  ↳ status | Slice 1 done 2026-12-19: SQLite store (plain SQL migrations, not Drift: D-25), command pipeline, outbox, encryption hook; acceptance tests pass. Slice 2 done 2026-12-19: business tables (schema v2) shared with the cloud, menu/table/visit/order/payment commands, cloud ingest tested (`docs/DATABASE_AND_SYNC.md`). Open: key custody, Android build, prototype on hub commands. `docs/BULA-104_STORAGE.md` | | | |
| BULA-105 | Pairing + pinned TLS + device auth + staff PIN (Argon2id, throttle, auto-lock) | 104 | 2 d | T10 subset: revoked device blocked, wrong PIN throttled |
| BULA-106 | Staff app shell: modes (hub/kitchen/payment phone), language switch, menu & table CRUD (manager) | 103,104 | 2 d | widget tests; Amharic no clipping |
| **Phase 2 — order to paid** |||||
| BULA-201 | Table visits + codes, waiter order, kitchen tickets, item status/reasons, timings | 105,106 | 4 d | T02, T03, T04 (LAN part) |
| BULA-202 | Bills, adjustments with approval, manual cash/digital payments, partial/multiple, close rules, internal receipt (non-fiscal) | 201 | 3 d | T05 manual cases (300+400, prepay+add) |
| BULA-203 | Reboot/recovery + outage paper flow + late entry | 202 | 1.5 d | T04 reboot; no lost committed command |
| **Phase 3 — SMS, cash, tips** |||||
| BULA-301 | Copy Weraje parser (with header), rules JSON, Kotlin parser, shared fixtures (synthetic) | approval D-07 | 2 d | Dart and Kotlin pass identical fixtures; T05 fixture list |
| BULA-302 | SMS flavor receiver → structured queue → hub; dedupe; matching screen; unmatched queue; TTS | 301, SPIKE-C | 3 d | T05 replay 100 → 1; T06 physical |
| BULA-303 | Shifts, cash movements, count, variance | 202 | 1.5 d | T07 cash |
| BULA-304 | Tips: extras, attribution change, settlement | 302,303 | 2 d | T07 tips (Abebe 50/40/10) |
| **Phase 4 — supplies, reports, cloud** |||||
| BULA-401 | Suppliers, purchases, kitchen receipt, expense link, waste | 202 | 2.5 d | T08 |
| BULA-402 | Local reports + CSV/PDF export + encrypted backup/restore drill | 401 | 2.5 d | restore gives identical totals |
| BULA-403 | Cloud API (language: D-27 pending; PostgreSQL schema and ingest rules done, see docs/DATABASE_AND_SYNC.md): tenants, auth+MFA, sync push/inbox/heartbeat, projections, RLS | SPIKE-B | 4 d | T09 cloud=local; T10 cross-tenant |
| **Phase 5 — web** |||||
| BULA-501 | Customer web: menu, code, cart, pending/ack/expired, waiter/bill request, pay screen, tip | 403 | 4 d | T01, T04 guest cases, T11 |
| BULA-502 | Owner web dashboard + exports + merchant account change flow | 403 | 4 d | T09 |
| BULA-503 | Provider admin: tenants, entitlement signing, device revoke, support access log | 403 | 2 d | T12, T10 |
| **Phase 6 — pilot** |||||
| BULA-601 | Polish, accessibility, performance on reference devices, security review | all | 4 d | T11, T10 full |
| BULA-602 | Signed release, install guide, support runbook, legal/fiscal checklist, 2–3 pilot sites | 601 | 5–10 d + pilot weeks | T13 |

Total build estimate: about 55–75 working days before pilot, plus pilot time.

### Review 03 links (2026-12-19)
QA-001…015 map onto existing tasks; there are no duplicate tasks. Status is in `docs/qa/CHATGPT_REVIEW_03.md` §2.
- BULA-104: QA-002 (journal and snapshots), QA-006 (persist tax snapshots).
- BULA-105: QA-001 (per-actor stream scope), QA-003 (Argon2id PIN, owner re-auth), QA-004 (pairing, revoke, replace).
- BULA-106: QA-005 (loading/error states), QA-013 (text-only mode), QA-015 (compact layouts).
- BULA-201: QA-008 (partial prep, reasons, served), QA-012 (visit codes).
- BULA-202: QA-006, QA-007 (allocation, reversals).
- BULA-302: QA-007 (SMS candidates).
- BULA-304: QA-009 (tips ledger).
- BULA-401: QA-010 (supplies).
- BULA-402: QA-002 (backup, restore, drill).
- BULA-501: QA-012 (guest web).
- BULA-502: QA-011 (dashboard maths).
- BULA-601: QA-014 (translation, long text).

The RBAC acceptance tests in `docs/RBAC_AND_PERMISSION_MATRIX.md` §6 join T10.

## C. Test plan summary

| Level | Tool | What |
|---|---|---|
| Unit (pure Dart) | `dart test` in hub_core, payment_parser | invariants §03.3, money, parser fixtures, idempotency |
| Unit (Kotlin JVM) | Gradle `testDebugUnitTest` | receiver privacy, Kotlin parser vs fixtures |
| Widget/golden | `flutter test` | screens at 3 sizes, Amharic rendering |
| Contract | JSON Schema fixtures run on Dart + PHPUnit | every command/event shape |
| API | PHPUnit / Pest | tenant isolation per endpoint, rate limits |
| Integration | Dart test starting hub server + 2 clients in-process | T04 without hardware |
| Device | adb scripts (as Weraje Ale's emulator tests) + physical checklist | T04, T06 |
| E2E web | Playwright (needs approval to install) | T01, T11 |
| Pilot | measured checklist | T13 |

Evidence rule: every report shows the exact command, counts and failures; no
results claimed without running them.
