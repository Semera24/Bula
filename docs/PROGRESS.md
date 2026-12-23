# Bula progress
Initial state: requirements packet only; not yet implemented.
Current phase: 2 — orders and bills (BULA-201/202/203, D-34) built in the engine and the prototype; app ↔ hub database wiring deferred by the owner. Earlier: phase 1 physical gates pending (see below).
| Task | Status | Evidence | Blocker | Next action |
|---|---|---|---|---|
| BULA-000 | Done (design only) 2026-12-19 | docs/phase0/00–07; environment check commands listed in 00 §1 | owner decisions D-01…D-14 | owner + independent review |
| BULA-101 | Done 2026-12-19 | scripts/check.ps1 ALL CHECKS PASSED (hub_core 15/15, staff 1/1, analyze clean) | — | owner review |
| BULA-102 (Spike A) | Emulator + PC part done 2026-12-19; physical gate PENDING | docs/spikes/BULA-101_102_REPORT.md, docs/spikes/bula-102/ | no physical device; SDK 37 download needs approval | physical run per report §6; fixes F-1…F-4 |

## 2026-12-19 — BULA-000 Phase 0
- Read README, CLAUDE.md, START_WITH_CLAUDE.md, docs/01–07, PROGRESS.
- Read-only environment check (Flutter 3.50.3, Dart 3.14.3, JDK 21, Android SDK 35/36, AVD dev_api34, no device attached, no PHP/PostgreSQL/Docker). `adb devices` started the local adb daemon; nothing else was started.
- Read-only review of Weraje Ale (GuangutBookKeeping @ c8b9c98): parser package, SmsReceiver, SmsPrivacy, BackgroundRunner, VoiceBridge. Not built, not tested, not modified.
- Web checks: Android local network permission page; Google Play SMS policy pages.
- No production code, no installs, no paid services.
- Known limitations: see docs/phase0/00_PHASE0_REPORT.md §9.

## 2026-12-19 — Phase 0 rev 1 + BULA-101 + BULA-102
- Owner approved D-01…D-14 with 14 review corrections; folded into docs/phase0/02 §8, 03 §5, 04 §2–4, 07 (Spike B networking).
- BULA-101: packages/hub_core (pure Dart), apps/staff skeleton, scripts/check.ps1. All packages resolved offline from the local cache; nothing installed or downloaded.
- BULA-102: spike app (foreground service specialUse + boot/update receiver), desktop hub, load client, cutting proxy, fault scripts. ~9,500 commands on emulator hub + 1,000 on Windows hub, 0 lost, 0 double effects. Results and failures in docs/spikes/BULA-101_102_REPORT.md.
- Failures/open: repeated crash with visible screen leaves the hub stopped (F-2); reboot recovery ~58 s after boot-completed on emulator (F-3); physical devices, API 37 permission, Samsung battery, PIN-locked reboot not tested.
- Git: committed locally only. Not pushed (repository is public; owner to confirm visibility).

## 2026-12-19 evening — BULA-102 physical (A36, USB only)
- Galaxy A36 Android 17: 7 runs × 500 commands passed (0 lost, all duplicates explained), p95 ≤ 34 ms, commit p95 1.4 ms. Crash 1 recovery 1.3 s.
- FAIL confirmed on Samsung: second crash → crash dialog → hub unreachable (F-2).
- Reboot with PIN: hub starts only after first unlock, 24 s after unlock (F-3).
- Phone Wi-Fi kept off (public library network). Wi-Fi LAN test pending a private network. Report §9.

## 2026-12-19 night — BULA-102 status
- Preliminary real Wi-Fi run (A36 hub ↔ PC, public library Wi-Fi, internet on): 500/0 lost, p95 384 ms.
- Owner has no second Android device: two-device private Wi-Fi gate DEFERRED to first pilot café / when hardware is available (owner decision).
- Review summary for ChatGPT: docs/spikes/BULA-102_REVIEW_SUMMARY.md. Next steps A–E there; none started.

## 2026-12-19 late — BULA-102b hardening (in progress) + BULA-103 prototype
- BULA-102b: readiness only after the hub answers its own pinned-TLS health check (F-7); hub in its own process with crash-loop guard, manual restart, UI and alarm watchdogs (F-2); minSdk 26. Tested on emulator API 34 and A36 API 37: crash recovery 1–6 s; 3 crashes in 10 min → halt + alert; force-stop is NOT self-recovered (opening the app recovers it). Evidence: docs/spikes/bula-102b/. Matrix: docs/ANDROID_COMPATIBILITY_MATRIX.md.
- A36 2-hour soak (Optimised): INTERRUPTED at ~34 min. The PC's USB adb forward was dropped. The hub stayed up (same process, ready). Not a valid result; rerun needed (soak_optimised_INTERRUPTED.md). Pending: Unrestricted soak, alarm tests, emulator UI-watchdog rerun, BULA-102b report.
- BULA-103: owner changed approach, prototype first. Interactive Flutter prototype in apps/prototype: 11 screens + home, English/Amharic, phone/tablet/web, demo data separated behind RestaurantRepository. analyze clean, 5 tests pass. 29 emulator screenshots + local web preview on 127.0.0.1:8090. See docs/prototype/README.md.
- Owner decided to keep painted food placeholders (D-20). Awaiting owner: Amharic native review; API 37 SDK (128.4 MB) and older emulator images (sizes in the matrix §3).

## 2026-12-19 night — ChatGPT review 03, Gate A (RBAC and recovery design, QA fixes)
- Review packet committed under docs/reviews/Bula_Review_03/. Response, feature inventory, QA-001…015 status and evidence: docs/qa/CHATGPT_REVIEW_03.md.
- hub_core: default-deny RBAC (roles, Y/D/O grants, device ceilings, audit journal without payloads, scoped streams). 53/53 tests. Design: docs/RBAC_AND_PERMISSION_MATRIX.md (defaults await owner confirmation, D-21).
- Prototype:
  - route guard and access-denied screen;
  - per-staff PINs (none shown), lockout, 3 min idle lock;
  - waiter scoped to own tables;
  - truthful Roles / Devices / Backup screens;
  - onboarding hub switch removed;
  - tax/service settings with per-order snapshot and non-fiscal note;
  - kitchen partial-ready, problem reasons and honest counts;
  - charts sum to 100 with an axis;
  - branded splash and icon.
  27/27 tests. 35 web screenshots per role, EN/AM.
- Backup design: docs/BACKUP_AND_DISASTER_RECOVERY.md. **Nothing is backed up yet.**
- A36 soak: the phone left adb; stopped at 700/1440; still not valid. The A36 needs `dumpsys battery reset`.
- Open: Android `--es route` deep links ignored by the release APK on the emulator (cause unknown); emulator unhealthy after 5 h.
- Next gate: Gate B, BULA-104 SQLite storage, journal and migrations (package download needs approval first).
- Git: local commits only; not pushed.

## 2026-12-19 late night — Gate B started: BULA-104 SQLite store
- Owner approved SQLite. `sqlite3` 3.9.3 + SQLite3MultipleCiphers (download: ~1-2 MB packages + 2.2 MB Windows DLL; hook took ~5 min on library Wi-Fi).
- `HubStore` interface; `SqliteHubStore`: schema v1, one transaction per command, WAL + synchronous=FULL, migrations, projection checked against events on open, encryption with a key, outbox. Hub logic unchanged; spike journal kept for the Android spike app.
- Tests: 67 pass on the journal, 65 + 2 skipped on SQLite (`HUB_STORE=sqlite`), including replay 100× = 1, stale refusal, tamper refusal, migration rollback, encryption, killed-process durability. `scripts/check.ps1` all passed.
- Not yet: domain tables (menu/tables/bills), key custody (owner unlock, recovery key), Android build of the store, device fault tests on SQLite. See docs/BULA-104_STORAGE.md.

## 2026-12-19 night — one database schema for hub and cloud (D-26)
- Owner: cloud on a Zergaw Cloud Server, same schema as the hub for sync, a proper RDBMS. Chosen: PostgreSQL (D-04) on a Zergaw Cloud Server (VPS); shared hosting does not fit. Nothing bought.
- `schema.dart` defines the 8 business tables once; generates hub SQLite (migration v2) and cloud PostgreSQL (`db/postgres/0001_bula_cloud.sql`, with row-level security).
- Hub commands: menu, tables, versioned tax settings, visits with guest codes, orders priced by the hub, kitchen partial ready/issues, serve, payments (reference de-duplication, no overpay), void, close only when settled.
- Cloud ingest (`sync.dart`): events in seq order, resend-safe, gap/conflict/stale-writer refused. Test: the cloud stand-in ends with exactly the hub's rows.
- Tests: hub_core 97 (journal) and 95 + 2 skipped (SQLite); `scripts/check.ps1` all passed.
- Not proven: the PostgreSQL file has not run on PostgreSQL (none installed; install needs approval). API transport, API language (D-27), prototype wiring are next.
- Git: local commit only; not pushed.

## 2026-12-20 — local PostgreSQL + A36 update
- Owner approved installing PostgreSQL with pgAdmin. EDB installer 17.12-4 (417 MB, SHA-256 matched winget, signed by EnterpriseDB), with server, pgAdmin 4 and command-line tools; StackBuilder left out. `listen_addresses` changed from `*` to `localhost` (laptop is on public Wi-Fi). Credentials in the Git-ignored `.env.postgres-dev`.
- `test/postgres_test.dart`: cloud schema, ingest, row-level security and constraints on real PostgreSQL; all 5 pass. Found and fixed: JSONB key order made resends look like conflicts.
- Cloud ingest is now async (`SyncDb` futures), as a real driver is.
- A36: prototype release APK reinstalled (SHA-256 23039619…, no source change since the build); `dumpsys battery reset` done.
- `scripts/check.ps1` all passed. Local commit only; not pushed.

## 2026-12-20 — Bula bowl mark (D-28) + pgAdmin dev database
- Brand mark: illustrated bowl of bula with spiced butter replaces the coffee bean and the letter mark (launcher incl. themed icon, splash, legacy mipmaps, web favicon/icons/loader, in-app mark). Web title and manifest now "Bula".
- Prototype: analyze clean, 27 tests pass. Release APK 49.7 MB, SHA-256 a540590c…8ada5, installed on the A36; the new mark was checked on the A36 start screen and the web sign-in page.
- `bula_dev` PostgreSQL database seeded for pgAdmin (`tool/pg_seed_dev.dart`).
- Owner asked for the brand colours in a form other apps and agents can use: `docs/brand/GUANGUT_BRAND_GUIDE.md` (palette, measured contrast, Flutter/CSS/Tailwind/Android code, navigation pattern, logo and credit rules). Measuring contrast found two weak spots, fixed: white text on the bright end of the gradient (2.85:1; the gradient now ends at #1273BF, 4.96:1) and small yellow text on blue (now white).
- The APK on the A36 predates that contrast fix (web build and tests include it).
- Local commit only; not pushed.

## 2026-12-20 — staff, devices and RBAC in the database (D-29)
- Owner asked where the user and RBAC tables are, and whether web and mobile share one database. Answer: one schema, two copies kept equal by sync (hub SQLite for the café, cloud PostgreSQL for the web apps).
- Domain schema v2: `staff_member`, `staff_role`, `staff_delegation`, `device`, and reference tables `rbac_grant`, `device_ceiling` (hub migration v3, `db/postgres/0002_staff_rbac.sql`, row-level security on the tenant tables).
- Genesis staff and devices are now system events; new commands `staff.enroll`, `staff.update`; inactive staff refused.
- Found and fixed: an owner could not grant a role it does not itself hold (for example waiter), so a new waiter could not be set up. An owner may now grant any role; managers are still capped at their own roles.
- `bula_dev` reseeded: 20 tables, the six demo staff by name, three devices, 56 permission grants.
- Tests: hub_core 106 (journal) and 104 + 2 skipped (SQLite), both including PostgreSQL; `scripts/check.ps1` all passed. Local commit only; not pushed.

## 2026-12-20 — Guangut colours, phone/tablet navigation, sign-in and sign-up, About (D-30)
- Brand colours changed to Guangut Software's shiny blue, yellow and white (app, Android launcher/splash, web icons). Red now means alerts only.
- Navigation: bottom bar with each role's main screens plus More (phone); collapsible blue sidebar (tablet). Screens beside the sidebar lay out for the width that is left. Menus list only screens the role may open.
- New screens: Welcome (staff sign in / register your café / invite code), Register your café, Join with invite code, About (Guangut Software logo from the owner's .ai file, developer, company, contact). Prototype forms validate but send and save nothing.
- Tests: prototype 35 pass (8 new: footer, menu, sidebar collapse, register and join validation, About, weak PINs); analyze clean. Checked in the browser at 375×812 and 1280×800.
- A36: release APK 50.3 MB (SHA-256 ab7bf366…07d4) installed; it opens on the new Welcome screen. The phone was then in use (Weraje Ale in front), so the signed-in screens were not driven on the A36.
- Local commit only; not pushed.

## 2026-12-20 — ring alerts for kitchen, waiter and cashier (D-31) + Play Protect finding (D-32)
- Alerts: order sent → kitchen; food ready / kitchen problem → that waiter; bill requested → cashier. Banner with OK, repeat every 20 s (4 rings at most), stops when the work is done; sound switch per device. Three original tones (`tools/prototype/gen_alert_sounds.py`). Android plays them natively (MainActivity, notification stream, no new permission); web uses an HTML audio element.
- Found and fixed: a banner appearing restarted the screen under it (lost its state); the frame now keeps a fixed layout. Also the guest menu's table pill was white on white after the contrast change; now yellow with dark text.
- Tests: prototype 41 pass (6 new alert tests); analyze clean. Tones checked: served and decoded in the browser; stored uncompressed in the APK so Android can play them.
- A36: release APK 50.6 MB (SHA-256 047a5fad…ae52) installed. The ring was not heard on the phone yet (the phone was not driven while possibly in use).
- Play Protect: the owner's manual install of Weraje Ale was blocked because it declares RECEIVE_SMS (and SYSTEM_ALERT_WINDOW, REQUEST_INSTALL_PACKAGES). Weraje Ale was not changed. Same risk for Bula's SMS receiver: D-32.
- Local commit only; not pushed.

## 2026-12-20 — Spoken alerts, paid alert, My day (D-33)
- Owner report: the cashier closing a bill did not alert the waiter. Cause: no such alert existed. Added "paid" (that table's waiter) and "tip recorded" (that waiter) alerts.
- Alerts now speak a short sentence after the tone, in English or Amharic, with the phone's own text-to-speech (Android TextToSpeech through the `bula/alert_sound` channel; web speechSynthesis). Fallback to English when the phone has no Amharic voice. "Spoken alerts" switch in the menu.
- New "My day" screen (`/today`) for waiter, kitchen and owner: today's orders only, totals, five sort orders; kitchen sees no prices. Orders now record placed/ready/served/paid times. Waiter tables get a sort button.
- Tests: prototype 51 pass (alerts 9, my day 6 new or changed); analyze clean. Checked in the browser at phone size (waiter and kitchen My day, Amharic, table sort).
- A36: release APK 51.1 MB (SHA-256 2d1a9137…33ec) installed over USB, data kept. The phone's default speech engine is Samsung's; Google's engine is also installed, and Bula prefers it when present (wider language coverage). The phone was not driven.
- Not yet verified: the spoken voice on the A36, and whether its Google engine has an Amharic voice (if not, it speaks English).

## 2026-12-20 — Phase 2: orders and bills (BULA-201/202/203, D-34)
- Owner: database wiring of the app comes later; go on with the next phase; no emulator tests for now.
- Engine (`packages/hub_core`, commit 66630ee): domain schema v3 (hub migration v4, cloud `0003_kitchen_bills.sql`): kitchen start/ready/cancel columns, late-entry marks, new `bill_adjustment` table. Commands `order.start`, `order.reject`, `adjustment.request`, `adjustment.decide`; `order.place` and `payment.record` accept a paper time up to 48 h back. Four-eyes approval, open-balance checks, close refused while a request is pending. Internal receipt text (`receipt.dart`, en/am, 32 columns, "Not a fiscal receipt").
- Tests: hub_core 129 pass on the journal store (real PostgreSQL included), 127 + 2 skipped on SQLite; new `phase2_test.dart` 22/22; schema test proves a v1→v4 step-by-step migration equals a fresh v4 database. `pg_seed_dev` reseeded local `bula_dev` (3 orders, 2 payments, 2 bill adjustments, 31 events).
- Prototype: kitchen "Refuse order" with reasons; cashier bill with per-line remove, discount (5 %, 10 %, round down), pending approvals, paid so far and balance, pay all / half / any amount, receipt; owner dashboard approvals list and "Approval needed" alert; waiter alert when the kitchen refuses. Fixed on the way: Reconcile cards overflowed by 7 px on tablet; the "Paid" confirmation did not show on the tablet layout; the receipt did not line up on the web (now label/amount rows on screen, fixed-width text kept for printing).
- Tests: prototype 60 pass (9 new in `bills_test.dart`); analyze clean. Checked in the browser at 1280×800: cashier asks to remove 1× Tej (pending, total unchanged) → owner approves on the dashboard (VIP 1 7,150 → 6,875 ETB) → owner discount round down 5 ETB (6,870) → receipt → half in cash (paid 3,575, balance 3,575) → kitchen refuses T11 (ticket leaves the board).
- APK: release build 51.3 MB done; NOT installed, the A36 was not connected.
- Not built yet: late-entry screen, waiter-side remove/discount request screen, manager delegation screen. The app still uses demo data, not the hub database.
- Local commits only; not pushed.

## 2026-12-21 — W1: cloud API (D-35)
- Owner accepted the handover plan's recommendations (`docs/WERAJE_HANDOVER_PLAN.md` §3): Contabo shared VPS, Dart cloud API (D-27 approved), no Docker Desktop for now, Play build without the SMS receiver at first, books kept for the legal period. Recorded as D-35.
- Owner approved downloading `postgres` 3.7.2 + `buffer` 1.2.3 + `charcode` 1.4.0 (about 232 KB). Nothing else installed.
- New `apps/cloud` (plain `dart:io`): `/health`; `POST /api/hub/sync` (hub token, runs hub_core's `CloudIngest` in a café-scoped transaction under row-level security); owner web sign-in (`/api/auth/login`, `/logout`, `/api/me`) with PBKDF2 passwords checked off the main isolate, 15-minute lockout after 5 wrong tries, per-address limit, HttpOnly SameSite=Strict session cookie; migrator that applies the shared schema files plus the cloud-only tables, records each with its SHA-256 and adopts databases set up earlier by psql; `bin/admin.dart` to create a café, an owner account and a hub token.
- Tests: `apps/cloud` 18 pass on local PostgreSQL 17 (RFC 7914 PBKDF2 vectors; migrations run once, edited migration refused; the cloud ends with exactly the hub's rows over HTTP in batches of 3; resend, gap and forged event; missing, wrong and revoked tokens; size and shape limits; another café sees nothing; sign-in, same answer for unknown login and wrong password, lockout and its end, 12-hour expiry, disabled account, JSON-only). analyze clean. Added to `scripts/check.ps1`.
- Ran the server on `bula_dev`: it adopted 0001–0003 and applied only `cloud_0001_web_auth`; `/health` ok; a sign-in for an unknown login got the generic refusal. The server listened on 127.0.0.1 only and was stopped after the check.
- Measured: a PBKDF2 round costs about 4.5 µs in pure Dart, so 310,000 rounds (~1.4 s) instead of OWASP's current 600,000 (~2.7 s); stored hashes carry their own count.
- Fixed: the "Commands (hub)" heading in `docs/DATABASE_AND_SYNC.md` had been dropped by the Phase 2 doc edit (9db0ae5); restored.
- Not done: hub side of the upload (the hub does not call the cloud yet), W2–W4.
- Local commit only; not pushed.

## 2026-12-21 — W2: public pages and subscription payments (D-35)
- Owner chose a separate company telebirr number for Bula (not Weraje Ale's). It is set in the operator pages, never in code.
- `apps/cloud`: telebirr receipt parser and checks ported from Weraje Ale's `telebirr.js` (amounts in santim from digits, no floating point; Addis time); public pages `/`, `/privacy`, `/delete-account`, `/pay` and private status links `/pay/s/<token>` (English, draft Amharic, no scripts, CSP); waiting payments checked again every 5 minutes and flagged after 24 hours; activation codes (`BU-XXXX-XXXX-XXXX`, only SHA-256 stored) redeemed by the café owner at `POST /api/me/activate`; operator pages under `/admin` (payments, codes, plans and receiver, deletion requests; admin and viewer roles; per-session form tokens); `admin.dart add-operator`; migration `cloud_0002_subscriptions`.
- Tests: `apps/cloud` 33 pass on local PostgreSQL 17 (18 W1, 7 receipt parser and checks, 8 W2 end to end over HTTP with a made-up receipt and no network: closed pay page, settings and plans, form tokens and viewer refusal, verified payment → code → paid until, code and transaction reuse refused, other café refused, unreadable receipt → waiting → verified or flagged after 24 h, wrong amount and too old flagged, approve and reject, operator codes and cancel, deletion request masked and pruned, Amharic page, SMS and balance not stored, logs without tokens or codes). analyze clean.
- Looked at the pages in the browser pane on 127.0.0.1:8091 (test database, fetcher that never reaches the network): pay page, status link, operator payments and codes, Amharic pay page, delete-account form. The server log showed `/pay/s/…` with the token hidden. Server stopped after the check.
- Not done: the app side (where the owner types the code), the office-phone SMS fallback for payments, Amharic native review, privacy policy review by the owner and a lawyer.
- Local commit only; not pushed.

## 2026-12-21 — W3: owner web dashboard
- hub_core: `dayReport` (`lib/src/report.dart`), the owner's day report as a pure function of entity states: sales, tips, payment mix, orders, average order, cancelled orders, approved discounts, voided payments, open tables and kitchen queue now, most sold items, the day's payments, waiting and decided approvals, staff. Addis days (UTC+3). Test café gained `runTwoDayFlow` (a late visit, a voided payment, discounts waiting and approved, an order still in the kitchen, across Addis midnight).
- `apps/cloud`: `/owner` pages (today, payments, approvals, staff, subscription with code entry) and `GET /api/me/report`. The cloud loads the synced states for one branch and day under row-level security and runs the same `dayReport`. Owner sees all; a manager sees money only with the "view financial reports" delegation. Forms need the session token and a same-site `Origin`. English and draft Amharic; no scripts.
- Built as server-rendered pages rather than Flutter web: D-36, accepted by the owner the same day.
- Tests: hub_core 133 pass (4 new report tests); `apps/cloud` 39 pass (6 new: cloud report equals the hub's report as JSON for 18–21 Dec, other café sees nothing, the pages' numbers, manager without delegation gets 403 except staff, form token, cross-site and `Origin: null` posts refused, code entered through the page, wrong password). `scripts/check.ps1` ALL CHECKS PASSED.
- Fixed: cloud test files raced on the shared PostgreSQL role (`tuple concurrently updated`, seen once in a full run); `apps/cloud/dart_test.yaml` now runs the files one at a time.
- Browser check on 127.0.0.1:8091 (test database): sign-in, 19 Dec dashboard (177.33 birr, 2 orders, matches the hub test), payments with the voided one struck through, Amharic on a phone-sized screen. It found a real bug the tests could not: with the server's `Referrer-Policy: no-referrer`, browsers send `Origin: null` on the page's own forms, so sign-in was refused. Owner pages now use `same-origin`; a test checks the header and that `Origin: null` stays refused. Server stopped after the check.
- Not done: approving from the web (the hub decides), the hub's own upload to the cloud, the app-side code entry, Amharic native review.
- Local commit only; not pushed.

## 2026-12-21 — W4: packaging and backups
- Owner accepted D-36 (W3 as server-rendered pages).
- `apps/cloud/Dockerfile`: Dart 3.14.3 builds native binaries with `dart build cli` (`dart compile exe` refuses: sqlite3's build hook), Debian bookworm-slim runs them as user 10001 with CA certificates; health check `admin health` (new command). `.dockerignore` sends only the sources. Base image tags checked to exist on Docker Hub (`dart:3.14.3`, `debian:bookworm-slim`, `postgres:17.12-bookworm`).
- `deploy/`: `compose.yaml` (bula-db with no internet, bula-api read-only with no capabilities and no published port, reached by the shared Caddy over the `web` network; bula-backup only with `--profile backup`), `db-init/01-api-role.sh` (the API role: login only, no BYPASSRLS), `Caddyfile.bula` (no access log, so pay status tokens are not logged), `.env.example`, backup image and scripts. `docs/DEPLOY.md`: hosting day step by step, backup key, off-server copy, cron, restore, updates.
- Backups: nightly `pg_dump` encrypted with gpg for the owner's public key (the server cannot read its own backups), 14 days on the server, off-server with rclone (B2 or R2, write-only key, bucket lifecycle deletes). `restore.sh` restores only into a new database.
- Tested on the laptop: native server from `dart build cli` answered `/health` and pages on 127.0.0.1:8092 (stopped after); init script on PostgreSQL 17 (role attributes, quoted password; scratch database and role dropped); `test-backup.sh` PASS (33 tables, 370 rows, same count and checksum; file unreadable without the key and no plain text in it), now a `scripts/check.ps1` step; a restored copy keeps forced row-level security on 17 tables and the API role's rights. Found and fixed while testing: psql variables do not work with `-c`; psql on Windows needs `PGCLIENTENCODING=UTF8`.
- Not tested: `docker build`/`compose` (no Docker on the laptop, D-35), rclone upload, Caddy. They run first on hosting day.
- Local commit only; not pushed.

## 2026-12-21 — Web and phone polish
- Owner asked for the same professional polish as Weraje Ale's admin: full blue sidebar that scrolls on its own, global search, sorting and pages on every table, account and theme management, adding staff, one picture in the phone header. Scope chosen: web and phone. Script choice left to the developer: D-37.
- `apps/cloud`, shared layout (`web_ui.dart`) for `/owner` and `/admin`: full-height blue sidebar (Guangut colours, D-30) with groups and icons, its own scroll; sticky top bar with title and search (Ctrl+K or `/`); account menu with profile, change password, appearance (light, dark, device; cookie), language and sign out; slide-out menu on phones; dates as `21 Dec 2026, 14:05`. Every table sorts by any column and pages by 25, keeping the other parameters; a filter box for longer tables.
- New owner pages: menu (read-only), team (owner only: add with a temporary password shown once, change role, reset password, turn off or on, delete; never one's own account), account (name, password), search (staff, payments by transaction number or amount on any day, orders by number, tables, menu, team, pages; payments and orders only for those who may see money).
- New operator pages: cafés (status, paid until, owners, accounts, last sync), team, account, search (cafés, café accounts, transaction numbers, codes, delete requests, operators). "Are you sure?" before rejecting, cancelling, retiring, resetting and deleting.
- Accounts (`accounts.dart`, migration `cloud_0003_accounts`): must-change-password, last sign-in, added by. A new or reset account can only open its account page until it chooses its own password; `/api/me` carries `must_change_password`. Row-level security on `web_account` writes: one café cannot add, change or delete another café's accounts (tested below the pages too).
- `/assets/bula.js` (2 KB, D-37) adds shortcuts only; every page works without it. Public pages keep no scripts. HTML escaping now leaves `/` as it is, so links read normally.
- Phone app (`apps/prototype`): signed in, the header shows only the person's photo (account menu); the Bula mark only when signed out. "Add staff" on the staff admin and the dashboard's "On shift" card: name and role, then a 6-character invite code (no 0/O/1/I/L) to give in person; the PIN button on each person makes a new code when they forget their PIN. Demo: the code is not stored until staff accounts move to the hub. Draft Amharic for the new words.
- Tests: `apps/cloud` 50 pass (11 new: team add, first sign-in, password change, reset, turn off, delete, own account refused, duplicate login, managers refused, other café refused at the pages and in the database, search by role and with LIKE wildcards, sorting, appearance cookie and safe return address, menu page, script served; operator team, cafés and search; table pages and sorting, search helpers, dates, frame escaping). `apps/prototype` 63 pass (3 new: add staff makes a code the join screen accepts, invite alphabet, one picture in the phone header).
- Browser check on 127.0.0.1:8091 and :8092 (test databases): owner dashboard, search, sorted payments, team page and its Manage menu, dark mode, phone width with the slide-out menu, operator payments and cafés. Fixed from it: "1 results", "1 checks", the add form defaulting to Owner (now the less powerful role), cramped row buttons (now a Manage menu), sidebar links turning light blue in dark mode, no page title on phones. No console errors. Servers stopped after.
- Not done: the Weraje Ale search and pagination the owner mentioned belong to Weraje's own session (this repo never changes Weraje). Amharic native review; staff invites stored on the hub; hosting day items.
- Local commit only; not pushed.

## 2026-12-21 — Production readiness, Phase 1 (Bula), branch hardening/phase1
- Independent server audit for both apps (report kept outside Git). Owner chose Ethiopian hosting, Zergaw 2 vCPU / 4 GB first (D-38). Owner ordered four production-readiness phases. This entry covers Bula's share of Phase 1. Weraje Ale's Phase 1 is being done in Weraje's own session; this session did not touch that repository except to read it.
- Backup: the history is in a Git bundle outside the repository (`audits/backups/bula-main-a490de7.bundle`, verified); work is on the branch `hardening/phase1`.
- Android cloud backup and device transfer off in the staff app, the demo and the hub spike (D-39). Checked in a built debug APK of the staff app: allowBackup=false, fullBackupContent=false, and the rules exclude every domain from cloud backup and device transfer. Not yet checked on a phone with `bmgr`.
- Release signing (D-39): Gradle reads an upload key from outside the repository; scripts to create the key (the owner types the password) and to build signed, obfuscated, split APKs with private debug symbols. Not run yet: the key does not exist until the owner creates it.
- First administrator: Bula has no web setup route. Operators and owners are created only with the `admin` command on the server. Behind Caddy, rate limits and lockouts use each client's own address (last X-Forwarded-For entry). That logic is now a separate tested function (5 new tests, including forged first entries and per-client lockouts).
- Secrets: full Git history of both repositories scanned (private keys, API keys and tokens, JWTs, committed key/env/database files): none found. Secret files on disk are git-ignored. `docs/PRIVATE_REPOSITORY.md` lists the steps to make the repository private; visibility is not changed.
- Not applicable to Bula yet: server URL and subscription enforcement in the apps (the hub uploader, B1, and the hub's subscription check are not built), licence-signing keys (Bula has none), passenger names (none).
- Local commit on hardening/phase1 only; not merged, not pushed.

## 2026-12-22 — Production readiness, Phase 2 (Bula): the hub's uploader, branch hardening/phase1
- `hub_core` `CloudUploader`: incremental, gzip, acknowledged, retried with growing waits, and recovering. It re-queues after a `gap`, and when idle it checks the cloud's position every 15 minutes so a restored cloud is refilled. It stops for a person on conflict, a newer hub, an unknown branch or a refused token. `SqliteHubStore` gained `markUnsyncedAfter`, `unsyncedCount` and `lastSeq`. Details in DATABASE_AND_SYNC.md.
- Cloud: `/api/hub/sync` accepts gzip (4 MB unpacked at most; broken gzip 400, other encodings 415, gzip bombs 413).
- Found by the end-to-end test and fixed: a hub with nothing to send never noticed that the cloud had been restored from an older backup. Now it asks every 15 minutes.
- Tests: hub_core 11 new (offline for days then catch-up, waits 2 s up to 5 min, lost answer, restored cloud while busy and while quiet, conflict / newer hub / refused token stop and keep the data, 413 halves, byte limit, one round at a time, https only). apps/cloud 5 new, end to end on PostgreSQL: a day uploads (gzip smaller than raw); a real `pg_dump` backup, more work, restore into a new database, and the hub refills exactly the missing events; server down then restarted on the same port; bad gzip, other encodings and a 6 MB gzip bomb refused.
- Measured (`packages/hub_core/tool/sync_bench.dart`, two made-up days of 150 orders with each visit spread over 30 minutes): second day 1,200 events, 662 requests, about 395 KB on the wire. Re-sending a 2-day window every 5 minutes: about 4.9 MB. 12 times less. Hub database 7.8 KB per order (encrypted SQLite, all tables and indexes).
- Not done: wiring the uploader into a running hub app (the hub's Android app is still the spike), and pairing (where the hub gets its token). Weraje Ale's sync is its own session's work.
- Local commits on hardening/phase1 only; not merged, not pushed.

## 2026-12-22 — Production readiness, Phase 3 (Bula): packaging, branch hardening/phase1
- Release builds: an obfuscated, per-CPU-type release build of the staff app was built here (debug-key fallback, since the owner's upload key does not exist yet): 11.0 / 13.6 / 14.7 MB for armeabi-v7a / arm64-v8a / x86_64. The symbol files (1.1–1.4 MB each) were written outside the app. The app's class name `BulaStaffApp` appears 0 times in the arm64 binary.
- Deployment (D-40): `deploy/build-images.sh` (on the Mac: build for linux/amd64, pack images and deploy files, checksums; `--api-only` for everyday releases); `deploy/server/install.sh` (checksums; keeps `.env` and keys; backs up with the running version; switches; waits for health; rolls back); `compose.yaml` no longer builds (build settings in `compose.build.yaml`).
- Server: `deploy/server/harden.sh` for Ubuntu 24.04:
  - admin user with key login; SSH keys only, no root login, AllowUsers; checked by `sshd -t` before reload, and SSH is left alone when no key is present;
  - ufw 22/80/443; unattended security upgrades with a night-time reboot only when needed; fail2ban for SSH;
  - Docker with capped logs; 2 GB swap; journald capped at 500 MB;
  - app folders, and a backups folder readable for the daily pull.
- Shared Caddy (`deploy/server/caddy/`): HSTS and nosniff on every site; Bula's block moved here; `files.<domain>` for APKs (resumable, week cache, no listings, log without queries and with masked addresses); a Weraje template, to be enabled only after Weraje's Phase 1 fixes.
- Monitoring: `deploy/server/monitor.sh` every 5 minutes: health through HTTPS, disk 80%, memory 15%, unhealthy containers, backups older than 26 h, certificates under 14 days. It alerts only on change, plus a daily reminder.
- Backups stay in Ethiopia: nightly gpg files in `/opt/bula/backups`; the owner's Mac pulls them daily (`pull-backups.sh`, never deletes); an optional second Ethiopian copy over SFTP. Replaces W4's Backblaze/Cloudflare copy.
- `docs/DEPLOY.md` rewritten for this flow.
- Tests: `deploy/server/test-install.sh`, 6 scenarios with a stand-in Docker: first install; upgrade backed up first; an unhealthy version rolled back; a tampered upload refused before loading; an `--api-only` release keeps the backup image; a bad version name refused. `deploy/server/test-monitor.sh`, 7 scenarios: all good; several problems in one alert; no repeat; daily reminder; server down; recovery reported once; disk threshold. Both now run in `scripts/check.ps1`.
- Found while testing and fixed: `df -P` column positions break when a disk name has spaces, so disk use is now read with `df --output=pcent`. My first upload-size estimate forgot that the backup image is PostgreSQL-based, hence `--api-only`.
- Not tested (no Docker or Ubuntu here, D-35): `docker build`/`compose`, Caddy and its configuration, `harden.sh` on a real server, `pull-backups.sh` against a server. These run in Phase 4 on the trial server. Image sizes are estimates.
- Local commits on hardening/phase1 only; not merged, not pushed.

## 2026-12-23 — Production readiness, Phase 4 (verification), branch hardening/phase1
- New tools, for re-running on the trial server:
  - `apps/cloud/tool/phase4_bench.dart`: real hub → server → PostgreSQL café days, optionally over a simulated link with broken connections and a mid-day outage;
  - `tools/phase4/link.dart`: a shared simulated uplink (speed, delay, breaks);
  - `tools/phase4/security_probe.sh`: 25 checks against a local server with the test database.
- Bula results:
  - Two direct days of 150 orders: all 2,423 events in the cloud, upload rounds p95 20 ms.
  - 2 Mbit/s with 40 ms delay: p95 273 ms.
  - With 126 broken connections and the cloud down for 30 minutes: every event arrived, none doubled, none left unsent.
  - Dashboard at 372 requests/s: p95 15 ms.
  - Cloud storage: 10.9 KB per order (before vacuum); about 1.07 KB per order in the nightly dump.
  - Security probe: 25 of 25 on the first run.
- Combined with Weraje Ale's server at its 8,000-taxi peak: neither slowed. A full report covering both apps is kept outside Git (`audits/2026-12-23_phase4_verification.md`), because it describes an unfixed Weraje issue.
- Disk: 60 GB at launch. 30 GB passes the 80% alert within the first year: about 26 GB at 1,000 taxis and 10 cafés, mostly Bula's 14 full nightly copies. Plan 80 GB and keep only 3–7 copies on the server (the owner's Mac keeps all) before about 20 cafés.
- Bandwidth: 10 Mbit/s confirmed for Weraje's current sync beyond about 2,000 taxis. 2 Mbit/s is enough once Weraje syncs incrementally.
- Not covered: the hub's subscription check and pairing (not built); Docker, Caddy and hardening on a real server; real VPS speed.
- Local commit on hardening/phase1 only; not merged, not pushed.

## 2026-12-23 — Weraje Group 1: free trial, renewal reminders, production guard (branch weraje/group1)

- Picked from Weraje Ale's work since 20 December (read only; Weraje not changed). Owner's answers: one plan with a free trial, 14 days, reminders only (D-41).
- Cloud migration `cloud_0004_service`: `trial_until` and `paid_once` on `tenant_subscription`; settings `trial_days` and `remind_days`.
- `createCafe` gives the trial; a code adds its months after the trial (`redeem` sets `paid_once`). `Subscriptions.service` returns the state (`none`, `trial`, `active`, `ended`), days left (a started day counts) and whether to remind.
- Owner pages: a reminder banner in English and Amharic on every page when due (warning while it runs, red once ended), with the renew link for the owner only. The subscription page names the state. `/api/me` has `service` for the app.
- Operator pages: "Ending soon or just ended" list and a Service column on Cafés; "Free trial and reminders" in settings (admin only, checked ranges).
- `BULA_PRODUCTION=true` (compose) refuses at start: non-HTTPS cookies, a non-https public URL, an API password under 16 characters, the API login equal to the tables' owner, trust-proxy off. The error names the variable, never the value.
- Already covered, so not rebuilt: owner-key-encrypted backups (W4), no web setup page for the first operator, no payment-provider keys stored.
- Tests: cloud 72 (was 60): `test/service_config_test.dart` (10, no database) and two end-to-end trial tests in `pay_test.dart` (trial, day-8 reminder in both languages, manager without the link, code after the trial, ended still readable, list leaves after 7 days; settings, viewer refused, trial 0).
- Amharic reminder text checked by Claude, not by a native speaker.
- Not done: the hub reading the service (the hub's subscription check), phone notifications (the app is not wired to the cloud yet), a look in a browser.

## 2026-12-23 — App ↔ hub wiring, stage 1: snapshot, mirror, live link (branch hub/stage1)

- Owner: "Start with the hub" (connect the staff app to the hub before Phase 3). Plan: stage 1 engine pieces (this entry); stage 2 the screens read and write through the hub (a hub-backed `RestaurantRepository`); stage 3 the hub runs inside the app on the hub phone, with pairing; stage 4 a test on the A36.
- `Hub.snapshotFor(role)` and `GET /v1/snapshot`: business state as of a `seq`, scoped like the stream (counter: all; kitchen: orders without money; payment phone: none).
- `HubMirror` (pure Dart): loads a snapshot and applies streamed events with `projectEntity`; throws `MirrorReset` when another hub writer took over or an event needs an entity it never saw.
- `HubLink`: connect, snapshot, follow the stream, reconnect with backoff and catch up, re-snapshot on request, `refused` for unknown or revoked devices, `send` for commands.
- Fix found by the tests: the stream server never read what a device sent, so a device's hang-up was noticed only at the ping timeout (about 10 s). It now drains incoming frames; the LAN tests went from 44 s to 4 s.
- Tests: `test/mirror_test.dart` 10 (4 without network: full café day from the start and from the middle equals a fresh snapshot; kitchen sees no money; old events ignored and resets; 6 over pinned TLS: two tablets see each other's changes, catch-up without a new snapshot, kitchen without money, unknown device refused, revoked while live, hub unreachable).
- Not done: the screens still use demo data (stage 2); the snapshot sends closed visits too (limit noted in DATABASE_AND_SYNC).

## 2026-12-23 — App ↔ hub wiring, stage 2a: the screens' store on hub data (branch hub/stage1)

- `apps/prototype/lib/hub/hub_store.dart`: `HubRestaurantStore` implements the screens' `RestaurantRepository` on the hub: staff, menu, tables (free, seated, ordered, ready, bill asked), orders with the prices they were taken at, kitchen start, portions ready and issues, serve, bill, adjustments (waiter asks, owner decides, owner's own approved at once), tax changes as new settings, cash payments in parts, and the table closing by the hub's rule. Alerts (new order, food ready, problem, refused, bill asked, approval needed, paid) come from the hub's events.
- `hub_port.dart`: `HubPort`, with `LocalHubPort` for the hub in the same process. The Wi-Fi port for other phones is stage 2b.
- Hub: `visit.request_bill` and optional `guests` on `visit.open` (state only, no new columns).
- Refused with a reason (`refusals`), never faked: digital payments (need the SMS phone's transaction number), SMS matching, tip payouts and added tips, supplies, expenses (D-42).
- The app now depends on `hub_core`; the web build still compiles (checked, 113 s) because nothing on the web path imports `lib/hub/`.
- Tests: prototype 70 (7 new in `test/hub_store_test.dart`: reading, a whole table end to end with the screens' total equal to the hub's, adjustments and four-eyes, kitchen refusal and alerts, permissions on menu and tax, refusals, PIN lockout).
- Not done (stage 2b): the screens showing refusals; the first-run menu and table set-up in hub mode; the Wi-Fi port with instant local feedback; a hub-mode start in the app.

## 2026-12-23 — App ↔ hub wiring, stage 2b: hub mode on one phone (branch hub/stage1)

- D-42 recorded as accepted by the owner ("Accept, start 2b").
- Refusals on every screen: `RestaurantRepository.refusals`; the app shows each new one as a notice with the hub's reason ("Not done · Tip: …"). The demo never refuses.
- Hub-mode start (`BULA_DEMO=false`, Android; a desktop with `BULA_HUB_DIR`): `lib/app/hub_boot.dart` (no hub types), `lib/hub/hub_boot_io.dart` (create and unlock), `lib/screens/hub_gate_screen.dart` (create the café, unlock after a restart). Web builds import a stub through a conditional import: checked, `flutter build web` succeeds and its JavaScript has no hub code.
- Key: from the owner's unlock phrase (D-43, proposed for review). PINs checked on the phone under that key. `Hub.deviceById` and `storeKeyFromPhrase` / `hmacSha256` / `sameBytes` added to hub_core (PBKDF2 and HMAC checked against RFC test vectors).
- First-run setup in hub mode: a menu step is added; Finish writes tax, tables (T1…, VIP 1…) and the menu, then opens the owner screen. Setup is owner only in hub mode; demo-only routes (welcome, sign-up, join, demo tour, guest menu) go to sign-in.
- Found and fixed while testing a fresh café: the owner dashboard showed built-in sample figures (86 extra orders, "+12%", top-dish counts) and crashed on an empty café; now only when `repo.isDemo`. The setup screen's bottom row overflowed a 390-px phone on the last step (an older bug, also in the demo); the button now shrinks. A "nothing added" notice no longer covers the Continue button.
- Found: Flutter takes sqlite3 hook options from the app's pubspec only; the app now asks for SQLite3MultipleCiphers itself (same 2.2 MB binary as D-25; checked by hash).
- Tests: prototype 82 (9 new in `test/hub_boot_test.dart` on the real encrypted store; 3 new widget tests in `test/hub_mode_app_test.dart`: create and set up, unlock with a wrong then right phrase, refusal notice); hub_core +5 (`test/key_derivation_test.dart`).
- Not done: building and running the hub-mode APK on the A36 (stage 4; the Android build fetches the sqlite3mc Android binaries); adding staff in hub mode (stage 3, with pairing); the Wi-Fi port for other phones; the payments step's choices are not stored (as in the demo); seats per table are 4 (VIP 6) until a table editor exists.

## 2026-12-23 — App ↔ hub wiring, stage 3: staff phones join over Wi-Fi (branch hub/stage1)

- D-43 recorded as accepted by the owner ("Accept, start stage 3"). The owner chose typed-code pairing; D-44 records the protocol (accepted by the owner, "Accept, start stage 4").
- hub_core: `pairing.dart` (one-time 12-character codes in memory, 10 minutes, single use, cleared after 10 wrong tries; code-bound proofs on both sides; `joinHub`), `POST /v1/join` on `LanServer` (4 KB body cap), `Hub.pairDevice`, SQLite migration v5 (`paired_device`, `local_secret`), `LanClient.redeemJoinCode`, `HubLink.events`.
- Android: `HubCert.java` makes the hub's EC P-256 certificate with platform crypto (no new library), over the `bula/storage` channel.
- App: a new phone chooses "Start the café here" or "Join a café" (address, code, own PIN). The owner or a manager adds staff on the hub phone and sees the code and the address. "I have an invite code" works on the hub phone and on a joined phone. Staff phones use `RemoteHubPort` (instant feedback, rollback on a later refusal). The status strip on the waiter, cashier, POS and kitchen screens shows the real connection.
- Fixes found by the tests: the hub's code maker used its own clock; the stores never closed the hub server or the Wi-Fi link when disposed; a join error other than a wrong code was shown as "wrong code" (now "not a Bula hub").
- Tests: hub_core +13 (`test/pairing_test.dart`, including a fake hub that never sees the code and whose relayed proof fails); prototype 91 (+9: seven two-phone tests over loopback TLS in `test/hub_two_phones_test.dart`, one joining through the screens to the "Connected" strip, and `test/hub_cert_test.dart`, which runs `HubCert.java` on the JDK and serves TLS from Dart with its output).
- Not done: building the APK and testing on the A36 (stage 4); an offline copy on staff phones (changes are refused when the hub is out of reach); a café name changed later does not reach staff phones; staff are added only on the hub phone; kitchen device role; per-person stream scoping (BULA-105).

## 2026-12-23 — App ↔ hub wiring, stage 4: hub mode on the A36 (branch hub/stage1)

- D-44 recorded as accepted by the owner ("Accept, start stage 4").
- Download approved by the owner (all architectures): the Android SQLite3MultipleCiphers libraries from the sqlite3.dart 3.9.3 release, checked against the package's hashes. Flutter builds arm64, arm and x86_64 (about 6.3 MB fetched); each APK carries `libsqlite3mc.so`, about 2 MB.
- Test build: `flutter build apk --release --dart-define=BULA_DEMO=false --dart-define=BULA_HUB_LOOPBACK=true` (60.3 MB, debug-signed, not for customers). `BULA_HUB_LOOPBACK` makes the hub phone listen on the phone itself only, so testing on a public Wi-Fi opens no port there; the laptop reaches it over USB with `adb forward`. Normal builds listen on the café Wi-Fi (D-44).
- On the A36 (Android 17), with made-up data, driven over adb: created the café (encrypted hub, unlock phrase), set it up (tables, one menu item), added a waiter and got a 12-character code; after reinstalling, the phrase unlocked the hub and the owner signed in with the app PIN. The laptop, as a staff phone (`tool/phone_hub_probe_test.dart`), joined with the code over TLS with the certificate made by `HubCert.java` on the phone, read the café (2 staff, 15 tables, 1 item) and sent an order; the phone's kitchen rang "New order · T1" with the waiter's name. The status strip said "This phone is the café hub · staff phones can connect".
- Found on the phone and fixed: (1) release builds had no INTERNET permission (Flutter adds it to debug builds only), so the hub could not open its port and quietly fell back to "hub alone"; the permission is now in the main manifest, and the reason serving failed goes to the device log. (2) On a hub that cannot serve, the invite dialog showed the demo's "48 hours" text; it now says the code lasts 10 minutes and other phones cannot connect yet. (3) The owner dashboard said "(demo data)" on a real café; now only in the demo (test added). (4) "Guest menu" was offered in hub mode and led to sign-in; now demo only.
- Tests: prototype 91, all pass.
- Not done: two real phones on a café Wi-Fi (needs a second phone and a private network, not the library Wi-Fi); timing the unlock on the A36 (it felt about 1-2 s, not measured); a customer build signed with the owner's upload key (D-39).
