# Decisions, unresolved questions and references
Date: 19 Dec 2026. Owner questionnaire is source of product intent. Below are proposed interpretations requiring approval.

## Decisions to validate
- Product name Bula; one branch per tenant in V1, target non-star small/mid businesses; start pilot with a narrow group.
- Shared lobby tablet and kitchen tablet, primary waiter per visit, optional owner/dedicated payment phone.
- QR static menu identifier plus temporary waiter-provided session access code (not merely an open table flag).
- Guest ordering direct to kitchen after hub acceptance; menu browsing public. When WAN unavailable, guest QR ordering may be unavailable; staff LAN ordering remains mandatory. No network means no guaranteed cross-device communication.
- Android hub candidate first; approve dedicated host only if physical spike demonstrates need. Determine device ownership/power/router setup, monthly hosting and support cost. Cloud authoritative read projections; local writer.
- Tips collected by restaurant; explicit intention and audited attribution; basic split payments, no item-level splitting. Confirm staff tip policy and tax/accounting treatment with local advisor.
- Provider catalogue manual first; automatic parsers only validated provider templates. Official app deeplinks/API need provider confirmation. Determine which owner phones/account(s) actually used; do not assume all providers permit payment links.
- Bookkeeping/exports not fiscal invoicing; owner/accountant confirm local tax, retention and compliant receipts before pilot. Record external fiscal reference.
- Basic purchase/receipt/expense rather than recipe inventory; no profit claims without appropriate accounting inputs.
- Monthly subscription; price undecided, manual activation first, offline grace and data access. Validate pricing with restaurants.
- Final brand/logo/domain and licensing terms undecided. No existing code inspected and no hardware feasibility tests performed yet.

## Research sources (checked 19 December 2026)
- National Bank of Ethiopia, financial institution directory: https://nbe.gov.et/financial-institutions/
- NBE banks: https://nbe.gov.et/financial-institutions/banks/
- NBE payment instrument issuers and operators: https://nbe.gov.et/payment-instrument-issuers-system-operators/
- NBE microfinance directory (Amharic): https://nbe.gov.et/am/የፋይናንስ-ተቋማት/አነስተኛ-የፋይናንስ-ተቋማት-ሥራ/
These directories establish institution/provider identity, not merchant API/deeplink availability or popularity.
- Google Play SMS policy: https://support.google.com/googleplay/android-developer/answer/10208820?hl=en — permission exception categories exist; approval required, no guarantee.
- Android SMS intents: https://developer.android.com/reference/android/provider/Telephony.Sms.Intents — validate against current installed target SDK.
- Android foreground-service restrictions: https://developer.android.com/develop/background-work/services/fgs/restrictions-bg-start — avoid unnecessary permanent service.
- Ethiopia Ministry of Revenue Tax Invoices Usage and Administration amendment directive 1099/2025: https://www.mor.gov.et/DomesticDirectives/1769229472244-478414636-pdf-1099.pdf — fiscal invoice requirements must be reviewed with qualified local accountant/authority. Restaurant menu QR or Bula internal receipt is not a statutory tax invoice.
These are planning references, not a certification of legal compliance. Claude must verify latest applicability, permissions and official integration documentation before implementation/release.

## Phase 0 proposals (19 Dec 2026, awaiting approval)
Full list with recommendations: docs/phase0/00_PHASE0_REPORT.md §4 (D-01 … D-14).
- P-01 Hub logic in a pure-Dart package (`hub_core`) so the same code runs on the Android lobby tablet or a PC fallback.
- P-02 Lobby UI calls hub in-process; kitchen and payment phone are thin LAN clients; no automatic failover, writer generation on restore.
- P-03 Pairing by QR with pinned self-signed certificate + one-time code; per-device Ed25519 keys; staff PIN separate (Argon2id).
- P-04 Hub dials out to cloud (push batches + long-poll inbox); guest order requests expire after 3 minutes; cloud refuses guest orders when hub heartbeat > 30 s old.
- P-05 SMS parsed inside the Kotlin receiver with rules shared with the Dart parser; only structured events stored; no raw body anywhere.
- P-06 No automatic payment allocation; cashier confirms every match.
- P-07 One supply purchase creates exactly one expense.
- P-08 Hub time authoritative; business-day cut-off setting (default 04:00).

## Sources added in Phase 0
- Android local network permission (ACCESS_LOCAL_NETWORK enforced for target SDK 37+): https://developer.android.com/privacy/local-network-permission
- Google Play permissions declaration / exceptions: https://support.google.com/googleplay/android-developer/answer/9047303

## Owner decisions (19 Dec 2026, after independent review)
D-01 conditional approve (Android hub first, pure Dart hub_core, Windows/Linux fallback) · D-02 spikes approved · D-03 verbal fallback accepted · D-04 native PHP 8.4 + Composer + PostgreSQL 17, install only when needed with separate approval · D-05 waiters' own authorised phones allowed · D-06 A36 + emulator + another device if available, no purchases · D-07 copy reviewed Weraje Ale code only · D-08 synthetic fixtures only in Git · D-09 no printer integration; PDF bills + outage sheet · D-10 accountant pending · D-11 no hosting purchase yet · D-12 identity in Phase 1, no domain yet · D-13 price at pilot · D-14 configurable cutoff, default 04:00, staff closes visits.
Review corrections 1–14 adopted (see docs/phase0 rev 1 sections). Repository is public: no push of code until the owner confirms visibility.

## BULA-102 proposals (awaiting review)
- P-09 Event-stream clients must resume from last seq; kitchen shows "reconnecting" < 3 s before "disconnected".
- P-10 Hub runs in its own Android process with a watchdog that restarts a stopped service (spike showed a repeated crash leaves it stopped).
- P-11 TLS private key generated in software, stored encrypted by an Android Keystore / Windows DPAPI key (dart:io cannot use non-exportable Keystore keys).
- P-12 Decide Direct Boot vs "unlock tablet after power cut" for hub start-up.
- P-13 Spike measurements use profile/release builds only.

## Sources added
- Android local network permission (hub accepting incoming connections also needs ACCESS_LOCAL_NETWORK at target SDK 37+), per owner's review of https://developer.android.com/privacy/local-network-permission (not re-fetched by Claude in this task).

## 19 Dec 2026 (night)
- Owner: no second Android device available; the two-device private Wi-Fi (WAN off) gate is deferred, not waived. Laptop must stay on library Wi-Fi (the session needs internet), so the phone-hotspot test was not run.

## Owner decisions (19 Dec 2026, review #2)
- D-15 Android range: minSdk 26; compileSdk/targetSdk 37 after compatibility testing; ARM64 + ARM32 (+ x86_64 for emulators). Waiter/kitchen clients Android 8–17 (8/9 legacy); hub and SMS receiver: Android 12+ with current security updates recommended.
- D-16 Power cut: the owner unlocks the hub after a reboot. No Direct Boot; financial data protection is not weakened for unattended start-up. Clients show accurate status and recovery steps.
- D-17 BULA-102b first. BULA-103 (visual prototypes) and BULA-104 (SQLite) may start after review even with the two-device test pending; the private Wi-Fi test without internet stays a mandatory gate before production. Financial-integrity and fault-injection tests are repeated after SQLite replaces the prototype journal. Windows/Linux fallback stays available.
- D-18 API 37 SDK and additional emulator images: download sizes reported first; install only after approval. Android 17-only permissions are not requested on older Android.
- D-19 Never claim a watchdog recovers from an Android force-stop.
- D-20 (2026-12-19) Prototype food images stay as original painted placeholders (`food_art.dart`). No photo downloads for now; revisit with owner-approved, licensed images.
- P-10 (own process + watchdog) and P-12 (unlock after power cut) are settled by D-16/BULA-102b; P-13 (profile/release builds for measurements) is adopted.

## BULA-102b proposals (awaiting review)
- P-14 Crash-loop guard: 3 hub failures in 10 minutes halt automatic restarts until the owner taps Restart. Tunable; chosen so a hub that cannot start stops draining the battery and says so, instead of restarting forever.
- P-15 The hub's Kotlin crash handler ends its own process after recording the failure (instead of Android's crash path), because Android's repeated-crash handling holds the process ~5 min and then does not restart the service. Cost: no Android system crash report for those crashes; Bula's own failure log replaces it.
- P-16 Ask the owner, on Android 12+, to grant "Alarms & reminders" for the hub app only if the alarm-watchdog evidence shows it helps on that device; never required.
- P-17 Load and fault scripts keep one adb-forward port per device (a shared port silently tested the wrong device once; that run was discarded).

## Sources added (BULA-102b)
- Android SDK repository indexes for download sizes: https://dl.google.com/android/repository/repository2-3.xml and https://dl.google.com/android/repository/sys-img/google_apis/sys-img2-3.xml (and -4/-5 variants), fetched 19 Dec 2026.

## Review 03 decisions (2026-12-19, owner to confirm D-21)
- D-21 (proposed) RBAC defaults from review 03 adopted for build: deny by default, Y/D/O grants, device ceilings, audit without payloads. Table and enforcement points: `docs/RBAC_AND_PERMISSION_MATRIX.md`. Behaviour changes vs BULA-102: waiters no longer accept kitchen tickets; managers need a delegation to revoke devices; unknown hub commands return 403 (was 400).
- D-22 Backup is not sync. Bula shows "Never backed up" until a verified backup exists. Targets in `docs/BACKUP_AND_DISASTER_RECOVERY.md` (RPO ≤ 1 h local, ≤ 24 h off-device; RTO ≤ 2 h) are proposals for pilot approval.
- D-23 Service charge and VAT are owner settings with an effective date; each order keeps a snapshot of the rates it was taken with. Bula is not a fiscal device and says so on bills.
- D-24 The kitchen marks food ready (also per portion); only the waiter (or owner/manager) confirms served. Returns need refund/void approval.
- D-25 (2026-12-19, owner said "go ahead … let have the sqlite") Hub storage: `package:sqlite3` 3.9.3 with the bundled SQLite3MultipleCiphers build (encrypted, MIT, no OpenSSL), plain SQL with versioned migrations instead of Drift for now. Rationale and tests: `docs/BULA-104_STORAGE.md`.

- D-26 (2026-12-19, owner: "it should be the same with the web app for sync … I will use Zergaw cloud server … a nice RDBMS") One schema for hub and cloud, generated from `packages/hub_core/lib/src/schema.dart`: SQLite on the hub, PostgreSQL on a Zergaw **Cloud Server** (VPS) for the cloud (D-04's PostgreSQL stands; Zergaw shared hosting does not fit). Events are the sync unit; the cloud projects them with the same Dart rules. Details: `docs/DATABASE_AND_SYNC.md`.
- D-27 (proposed, owner to decide) Cloud API in Dart instead of PHP/Laravel (D-04), so the cloud runs the hub's own command, money and projection code instead of a second copy in PHP. Web apps in Flutter web. Until decided, everything built is language-neutral SQL plus Dart rules.

- D-28 (2026-12-20, owner: "Bula is a kind of Ethiopian food … remove the coffee logo") The brand mark is an illustrated bowl of bula with spiced butter in the well, after the owner's reference photo. It replaces the coffee bean (launcher, themed icon, splash) and the letter mark in the app. Source: `apps/prototype/brand/bula_bowl.svg`. The Android vector, the Flutter painter (`tools/prototype/gen_bula_mark.py`) and the PNG icons (`tools/prototype/render_icons.mjs`) are generated from it. The roasted-brown brand colour stays.
- D-29 (2026-12-20, owner: "Where is the user table, RBAC table … we will use the same database") Staff, roles, delegations and devices are events and tables (`staff_member`, `staff_role`, `staff_delegation`, `device`) in both the hub and the cloud copy, plus read-only reference tables `rbac_grant` and `device_ceiling` generated from `authz.dart`. One schema, two copies (hub SQLite for the café staff phones, cloud PostgreSQL for the web apps), kept equal by sync. PIN verifiers stay hub-only; web sign-in accounts come with the cloud API (BULA-403). An owner may grant any role.
- D-30 (2026-12-20, owner: "change the Brand Color … a nice shiny Blue with Yellow and white, these are my company Guangut logo"; "the main actors button let put in the footer, others in toggle"; "Add About: Developed by Yonas Sayfu, Guangut Software") Bula uses Guangut Software's colours: shiny blue (#0B5FA5, gradient #0A4F8F → #1273BF; the brighter #1AA3E0 only on the icon tile), yellow #FFC20E for fills, highlights and the selected item (never small text), white grounds; red only for alerts. Full guide for this and other Guangut apps: `docs/brand/GUANGUT_BRAND_GUIDE.md`. This replaces the roasted brown of D-28; the bowl mark itself stays and now sits on blue. Staff screens get a bottom bar with each role's main screens plus a menu for the rest (phone), or a collapsible sidebar (tablet). The app opens on a Welcome screen (staff sign in, register a café, invite code); the screen list moves to a demo-only tour. Staff do not sign up themselves: owners invite them. About shows the Guangut Software logo (converted from the owner's own file), the developer and the contact address.
- D-31 (2026-12-20, owner: "when he sent, let have a beep/ring tone for the receiver … the kitchen … the waiters … the cashier") Staff alerts ring the person who must act next: a sent order (waiter or guest QR) rings the kitchen; food ready or a kitchen problem rings that order's waiter only; a bill request rings the cashier. Owners hear an alert while on that role's screen. Each alert shows a banner (OK answers it; tap opens the screen), rings again every 20 s up to 4 times, and stops by itself when the work is done (order started, served, table paid). Tones are Bula's own (synthesised by `tools/prototype/gen_alert_sounds.py`), one per role. On Android they play on the notification stream, so they follow the phone's notification volume and silent mode, and there is a per-device sound switch in the menu. In production the hub sends these alerts to the right devices over the café network.
- D-32 (2026-12-20, found while checking the owner's sideload of Weraje Ale) Google Play Protect blocks installing, from a browser, messaging app or file manager, any app that declares high-risk permissions such as RECEIVE_SMS or READ_SMS, a notification listener or accessibility, because these are often abused for financial fraud. Bula's payment-phone SMS receiver (P-05) will meet the same block. A USB install (adb) is not blocked. Distribution plan to settle before pilot: Play Store with an approved SMS permissions declaration (not guaranteed), or managed devices (Android Enterprise private app), or USB installs by Bula staff. Never ask customers to turn off Play Protect. Source: https://developers.google.com/android/play-protect/warning-dev-guidance
- D-33 (2026-12-20, owner: "when the cashier finished and approved the waiters didn't receive … instead of ding dong … use simple voice … they use headphones or in their pocket"; "add a tab for waiters and the kitchen what they do through the day, renewed per day … add sorting") Extends D-31. (1) Closing a bill (cash, or a matched mobile-money payment) rings that table's waiter ("Paid · T2"); recording a tip rings that waiter only (owners never hear a tip). (2) After the tone, the phone speaks one short sentence in the staff member's language ("Food is ready, table 5", "Table 2 is paid. The receipt is done.", "You got a tip, 50 birr"), using the phone's own offline text-to-speech voice: no recordings, no internet, no new permission. If the phone has no voice for Amharic, it says the English sentence. Both follow the notification volume and go to headphones when plugged in. Separate menu switch "Spoken alerts" besides "Alert sounds". (3) "My day" (`/today`): waiters see their own orders since midnight with totals (orders, served, paid, sales, tips); the kitchen sees all of today's tickets without prices (tickets, done, in the kitchen, dishes made, average time); the owner sees the whole café. Sorted newest, oldest, by table, amount (not kitchen) or status. It starts empty every day at local midnight; older days stay in the database for the back office. (4) The waiter's tables can be sorted by number, status (most urgent first) or waiting longest. Cashier has no "My day" (the Payments screen is the cashier's day list).
- D-34 (2026-12-20, owner: "let proceed to the next phase … no need emulator test for now"; Phase 2 BULA-201/202/203 per `docs/06_ROADMAP_AND_ACCEPTANCE.md`) Orders and bills. (1) The kitchen may **refuse** an order it has not finished (new or preparing) with a reason (out of stock, kitchen closing, equipment problem, sent twice). The order is cancelled, leaves the bill, and its waiter is alerted ("refused"). The hub refuses this if the bill would then be less than what was already paid. Kitchen start and ready times are recorded (`started_at/by`, `ready_at`); the first portion marked ready counts as the start. (2) Removing a line (or part of it) and giving a **discount** are bill adjustments (`bill_adjustment`). Anyone who can work the bill may ask; only someone with approve-refund/void (owner, or a manager with that delegation) may decide, and never their own request (four eyes); the owner's own request is approved at once. The amount of a removed line is its price at the order's own service/VAT rates. An adjustment can never take the bill below what is paid or pending, and a bill with a pending request cannot close. The owner is alerted ("Approval needed · VIP 1") on any screen and approves from the dashboard. (3) **Split and partial payments**: the cashier may take all, half or any amount by any method; the bill stays open with its balance until fully paid. (4) **Late entry after a paper outage**: an order or payment may carry the paper time (`occurred_at`), at most 48 h back and not in the future; it is stored as its own time with `entered_late_at` set, and uses the tax setting of that time. Engine only for now; no app screen yet. (5) The **internal receipt** (32 columns, English or Amharic) lists lines, service, approved adjustments, total, VAT, payments and balance, and always ends "Internal receipt. Not a fiscal receipt." (D-23). (6) Domain schema v3 adds these columns and the `bill_adjustment` table to both copies (hub migration v4, cloud `0003_kitchen_bills.sql`); new columns on old tables are nullable, so v2 data migrates unchanged.

## Sources added (BULA-104)
- sqlite3 package docs and hook options (README, doc/hook.md) from https://pub.dev/packages/sqlite3 version 3.9.3; release binaries and sizes from https://github.com/simolus3/sqlite3.dart/releases/tag/sqlite3-3.9.3, fetched 19 Dec 2026.

## Sources added (D-26)
- Zergaw Cloud Server and shared hosting pages, fetched 19 Dec 2026: https://zergaw.com/cloud-server/ , https://zergaw.com/shared-hosting-platform/ , https://zergaw.com/ , https://shop.zergaw.com/?p=143 . No PostgreSQL-specific or managed database product was listed.
