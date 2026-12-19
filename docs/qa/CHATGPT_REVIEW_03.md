# ChatGPT review 03: response and checkpoint (Gate A)

Packet: `docs/reviews/Bula_Review_03/`, committed as received. Date: 2026-12-19.

Scope this round:
- RBAC and recovery design;
- hub RBAC as real, tested code;
- prototype fixes in priority order;
- evidence.

Not started this round: Gate B (BULA-104 SQLite storage). It is the next gate.

**Real vs simulated.** "Real" means tested code that runs, in `packages/hub_core`. "Prototype" means the Flutter UI in `apps/prototype` running on an in-memory demo store: it is clickable, but it has no persistence, no network and no hub. Mock-ups from the packet (`02_proposed_UI/`) were used as references only. Nothing here calls a mock-up validated.

## 1. Feature inventory

| Area | State | Where | Note |
|---|---|---|---|
| LAN hub, command journal, idempotency, fencing, pinned TLS | **Real, tested** (spike) | hub_core, tools/spikes | BULA-102/102b; Android hub process, watchdogs |
| RBAC: roles, grants, device ceilings, audit | **Real, tested** | hub_core `authz.dart` | 33 new tests; see `docs/RBAC_AND_PERMISSION_MATRIX.md` |
| Route guard, per-staff PIN, lockout, idle lock | **Prototype** | apps/prototype | real behaviour in the UI, but PINs live in the demo store, not hashed on a hub |
| Waiter floor scoped to own tables | **Prototype** | waiter, POS, tips | hub-side stream scoping per actor is missing (BULA-105) |
| Kitchen partial prep, issue reasons, waiter serves | **Prototype** | kitchen, waiter | hub maps served→confirmServed and returned→approveRefundVoid (real) |
| Tax/service settings, per-order snapshot, non-fiscal note | **Prototype** | admin Settings, cashier | integer santim; unit-tested maths |
| Payment-mix percentages, chart axis | **Prototype** | owner dashboard | largest remainder, sums to 100; unit-tested |
| Owner screens for roles, devices and backup | **Prototype, truthful** | admin | they state "not built" / "Never backed up" |
| Branded splash and launcher icon | **Real** (Android resources, web loader) | android/res, web/index.html | |
| Cashier: cash and digital confirm, SMS candidates | Partial (mock) | cashier | no allocation or reversal audit yet → BULA-202/302 |
| Tips: payable vs paid, approval history | Partial (mock) | tips | role scoping done; ledger → BULA-304 |
| Supplies: receipts, counts, waste | Partial (mock) | supplies | → BULA-401 |
| Customer QR visit verification | Mock only | qr_menu | → BULA-201/501 |
| Storage (SQLite), migrations, encrypted DB | **Missing** | | Gate B, BULA-104 |
| Backup, restore, recovery key | **Missing** (design only) | | `docs/BACKUP_AND_DISASTER_RECOVERY.md`; BULA-402 |
| Device pairing, revoke and re-pair, hub replacement | **Missing** (spike pairing only) | | BULA-105 |
| Cloud API, owner web, provider admin | **Missing** | | BULA-403/502/503 |

## 2. QA register → backlog and status

Status key:
- **Fixed (proto)**: fixed in the prototype and covered by a test.
- **Partly**: some of the acceptance criteria are met.
- **Open**: not addressed this round.

| QA | Pri | Status | What changed / what is left | Backlog |
|---|---|---|---|---|
| QA-001 | C | **Fixed (proto) + hub real** | route guard with sign-in and denied screens; a waiter sees amounts and actions only for own or free tables (others' tables show occupancy only); tips scoped by role. The hub enforces the matrix. **Left:** per-actor stream scoping on the hub | BULA-105, 201 |
| QA-002 | C | **Design + truthful UI** | DR design written. The owner screen says "Never backed up", "Not tested". **Left:** everything in BULA-104/402 | BULA-104, 402 |
| QA-003 | C | **Fixed (proto)** | no PIN on screen; per-staff PINs; 5 tries → 30 s lock; 3 min idle lock; keypad fits a 390×844 phone; demo launcher only with `BULA_DEMO`. **Left:** Argon2id on the hub, owner re-auth | BULA-105 |
| QA-004 | C | **Fixed (proto)** | onboarding hub switch removed; an owner-only pairing notice replaces it; the Devices screen lists the three connection states. **Left:** real pairing, revocation, replacement | BULA-105 |
| QA-005 | H | **Partly** | branded Android 8–11 splash, Android 12+ splash, adaptive icon, branded web loader. The blank `waiter_am` capture was not reproduced this round (see §4) | BULA-106 |
| QA-006 | H | **Fixed (proto)** | owner-set service and VAT (inclusive or added), effective date, snapshot per order, "Not a fiscal receipt". **Left:** persistence and audit of changes | BULA-104, 202 |
| QA-007 | H | **Partly** | bill shows configured rates and the non-fiscal note. **Left:** paid/due allocation, SMS candidate approval, audited reversals | BULA-202, 302 |
| QA-008 | H | **Fixed (proto)** | header shows "N in progress · M ready", which matches the columns; per-portion ready counts; issue reasons reach the waiter; the kitchen cannot mark served | BULA-201 |
| QA-009 | H | **Partly** | a waiter sees only own tips; only cashier or owner records tips; only the owner pays out. **Left:** payable vs paid ledger, idempotent payouts | BULA-304 |
| QA-010 | H | **Open** | | BULA-401 |
| QA-011 | H | **Fixed (proto)** | largest-remainder percentages always sum to 100; the centre equals the sum of the legend's digital values; bar axis in birr; "today so far (demo data)" label. **Left:** date-range picker; sales vs receipts | BULA-502 |
| QA-012 | H | **Open** | | BULA-201, 501 |
| QA-013 | M | **Owner decision D-20** | painted placeholders kept by the owner. A text-only compact mode is still open | BULA-106 |
| QA-014 | M | **Partly** | all new strings added in EN and AM. Native Amharic review still pending (owner) | BULA-601 |
| QA-015 | M | **Open** | | BULA-106 |

## 3. Evidence

### Commands and results (2026-12-19, Windows laptop, Flutter 3.50.3 / Dart 3.14.3)

| Command | Where | Result |
|---|---|---|
| `dart analyze --fatal-infos` | packages/hub_core | No issues found |
| `dart test` | packages/hub_core | 53 passed, 0 failed (33 are new RBAC tests) |
| `flutter analyze` | apps/prototype | No issues found |
| `flutter test` | apps/prototype | 27 passed, 0 failed (`screens_smoke_test.dart` + `money_and_kitchen_test.dart`) |
| `flutter build apk --release` | apps/prototype | app-release.apk 49.5 MB, SHA-256 `23039619b6aa21242508a3daf6f0c3d6fa2d8f4d2c13f728f08e22df1a2d1895` (demo build; debug signing key; not committed) |
| `flutter build web --release` | apps/prototype | built; served on 127.0.0.1:8090 only |
| `node tools/prototype/web_shots.mjs <msedge.exe> docs/qa/review03_screens/web` | repo root | 35 screenshots (headless Edge, device emulation 390×844 phone and 1280×800 tablet, 2× scale) |

### Screenshots: `docs/qa/review03_screens/`

`web/`: EN and AM, per role, from the web build of the same code as the APK.

| File pattern | Shows |
|---|---|
| `phone_*_02_login` | no PIN shown; keypad on screen |
| `phone_*_03_waiter_abebe` | Abebe sees amounts on his T2/T5; Hirut's T4 shows occupancy only |
| `phone_*_05_kitchen_tigist`, `tablet_*_05_kitchen_tigist` | header "3 in progress · 1 ready" matches the columns; ready ticket says "Waiting for the waiter to serve"; problem flags |
| `phone_*_06_cashier_meron`, `tablet_*_06_cashier_meron` | cashier view |
| `phone_*_07_tips_abebe` | waiter sees only his own tips; no Add tip / Pay out |
| `*_09_owner_selam` | payment mix 36+15+8+35+6 = 100 %; centre 92 % = 100 − 8 % cash; bar axis; "demo data" label |
| `phone_*_D1…D4` | **denied evidence**: waiter→cashier, kitchen→owner, cashier→admin are denied; signed out→kitchen asks for sign-in |
| `tablet_*_11_admin_{rolesNav,devicesNav,backupNav,settings}` | roles matrix; no paired devices ("not built"); "Never backed up / Not tested"; service and VAT settings |
| `phone_en_01_onboarding` | no hub switch |

`android/phone_en_00_coldstart_splash.png`: the branded Android 12+ splash on the API 34 emulator (release APK).

### Synthetic end-to-end scenario (required by CLAUDE_TASK)

**Not run end to end this round.** Each step needs persistence, a repository connected to the hub, and backup and restore. None of these exist before Gate B (BULA-104), BULA-105 and BULA-402.

What is covered now, in the prototype's in-memory store only:
- open table → send → kitchen partial → ready → served: widget and unit tests;
- the bill using the tax snapshot: unit test;
- cash or digital confirmation: existing screens;
- owner totals: dashboard.

Not covered:
- an approved-tip ledger;
- close with audit;
- a verified restore with replay protection.

The hub side has real tests for replay protection (`replay 100× = 1 effect`, revoked or removed-role replay denied), but not after a restore.

## 4. Remaining failures and risks

- **A36 2-hour soak: still not valid.**
  - The USB adb forward dropped twice, then the phone left adb completely.
  - The run was stopped at 700 of 1440 orders.
  - Cleanup did not run, so `dumpsys battery reset` is still needed on the A36.
  - See `docs/spikes/bula-102b/a36/soak_optimised_INTERRUPTED.md`.
- **Two-device LAN test without internet:** deferred. The owner has no second device.
- **API 37 SDK:** not installed. It waits for owner approval (128.4 MB).
- **QA-005 blank capture:** the likely cause is the capture being taken before the first frame on a cold start. It is not proven. The new branded splash means a capture taken that early now shows the brand, not white.
- **Android deep links (`--es route`) are not honoured** by this release APK on the emulator: it opens the launcher in English. `docs/prototype/README.md` documents them for the BULA-103 profile APK. Web deep links work. Cause not found yet. The emulator was also unhealthy (5 h uptime, memory pressure, a system ANR dialog, a 7.6 s cold start). Tracked under BULA-106, and to be rechecked on a freshly booted emulator and on the A36.
- **Cold start on the emulator took 7.6 s** (`am start -W` TotalTime 7587 ms). A screenshot taken 5 s after launch shows only the splash. That matches the earlier blank `waiter_am` capture (QA-005). The capture now shows the brand instead of white.
- **Status labels still truncated** on 390 px phones in Amharic (summary tiles, hub bar): QA-014 / QA-015.
- **The hub status bar is simulated** ("Local network · hub online"). The prototype has no hub connection.
- **Demo dashboard figures** (order count, "+12%") are fixed demo values. They are labelled as demo data and are not computed.
