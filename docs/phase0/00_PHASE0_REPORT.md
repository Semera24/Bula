# Bula — Phase 0 report (for owner approval and independent review)

Date: 19 December 2026 · Author: Claude Code (Opus 5.5) · Status: **awaiting approval**
Scope: design and feasibility only. No production code was written, nothing was
installed or upgraded, no paid service was used, and no other project was changed.

Detailed documents in this folder:
- `02_ARCHITECTURE_AND_SYNC.md` — hub, fallback, pairing, command/event contract, guest QR flow, folder layout, dependencies
- `03_DATA_MODEL.md` — ERD, tables, constraints, invariants, migrations
- `04_SMS_PAYMENTS_AND_REUSE.md` — Weraje Ale reuse review, SMS design, matching, providers, Play policy, fiscal gaps
- `05_THREAT_MODEL.md` — STRIDE table
- `06_WIREFRAMES.md` — navigation map and 8 low-fidelity screens
- `07_BACKLOG_SPIKES_AND_TESTS.md` — numbered backlog, spikes with exact commands, test plan

---

## 1. Environment (read-only check, 19 Dec 2026)

| Tool | Result | How verified |
|---|---|---|
| Project root | `C:\Users\yonas\TheProject\Bula`, 11 starter files, was not a git repo | `ls`, `git status` |
| Flutter | 3.50.3 stable (2026-12-10), Dart 3.14.3, DevTools 2.61.0 | `flutter --version` |
| Java | Temurin OpenJDK 21.0.13.1 LTS (`JAVA_HOME=C:\Users\yonas\dev\jdk-21`) | `java -version` |
| Android SDK | platforms 35, 36; build-tools 36.0.0; NDK 28.2.13676358; cmdline-tools latest; emulator; platform-tools (adb) | directory listing of `%LOCALAPPDATA%\Android\Sdk` |
| Gradle | not on PATH; wrapper distribution 9.5.0 cached (used by Weraje Ale) | `~/.gradle/wrapper/dists` |
| Kotlin | no standalone compiler; Kotlin Android plugin 2.4.20 via Gradle (Weraje Ale settings) | Weraje Ale `settings.gradle.kts` (reported by its build files, not built now) |
| Android Gradle Plugin | 9.3.1 (Weraje Ale) | same |
| Emulator | 1 AVD: `dev_api34` (API 34, Google Play image) | `emulator -list-avds` |
| Physical devices | **none connected** at check time (owner's Galaxy A36, Android 17, was used for Weraje Ale — *reported*, not seen today) | `adb devices -l` (this started the local adb daemon) |
| Node / npm | 26.13.1 / 11.20.0 | `--version` |
| Python | 3.12.10 | `--version` |
| Git | 2.56.1; identity configured | `git --version`, `git config` |
| PHP, Composer, Laravel installer | **not installed** | `command -v` |
| PostgreSQL / MySQL | **not installed** (only Android's `sqlite3` tool) | `command -v` |
| Docker | **not installed** | `command -v` |
| GitHub CLI | **not installed** | `command -v` |

Gaps blocking later phases: PHP 8.4 + Composer + PostgreSQL (or Docker) for the
Laravel backend (Phase 4, Spike B); at least two physical Android devices + one
SIM phone for Spikes A and C; Playwright for web E2E (later).

## 2. Requirements review — conflicts and gaps

1. **Hub device vs shared lobby tablet.** The hub must be a powered, pinned, always-on
   device, while the lobby tablet is also the waiters' POS. Works only if the lobby
   tablet stays at a fixed counter on a charger. If waiters carry it to tables, the
   hub becomes unreliable → need a fixed lobby tablet, or the PC fallback hub.
2. **One lobby tablet for all waiters** will queue staff at peak time. Proposed
   option (D-05): allow waiters' own Android phones as additional paired POS
   clients in V1 (same app, role "pos"). No extra hardware cost.
3. **Android 17 local network permission.** Apps targeting API 37+ need a runtime
   `ACCESS_LOCAL_NETWORK` grant; NSD-resolved addresses are exempt for clients.
   Pilot devices may run Android 17. Server-side behaviour is unverified → Spike A.
4. **Guest QR ordering depends on internet at the café** (hub must reach the
   cloud). With WAN down, guests are told immediately to order verbally. The spec
   accepts this; owner should confirm (D-03).
5. **Raw SMS storage.** Weraje Ale stores balance-masked SMS bodies; Bula forbids
   any raw body. Requires moving parsing into the Kotlin receiver with a shared
   rules file and shared fixtures (04 §2).
6. **Parser evidence is thin**: one real sample per provider format. Need ≥ 3
   incoming + outgoing + failed samples per provider before "verified" status.
7. **Printing not specified.** No receipt or kitchen ticket printer is in scope.
   Paper contingency needs at least a printed outage sheet. Ask whether pilot sites
   have Bluetooth/LAN thermal printers (D-09).
8. **Fiscal receipts.** Bula's receipt is internal; VAT/TOT businesses still need
   their fiscal device/e-invoice route (MoR directive 1099/2025). Accountant input
   needed before pilot (D-10).
9. **Tax/service charge math** is undefined: inclusive vs exclusive VAT, service
   charge base, rounding to santim or to 0.50/1 birr. Needed before BULA-202.
10. **Business day** crosses midnight for late venues → day cut-off setting (default 04:00).
11. **Kitchen "served" state** belongs to the waiter, not the kitchen — modelled as
    `order.item_served` from lobby.
12. **Supply purchase vs expense double counting**: resolved by "one purchase
    creates exactly one expense" (UNIQUE link).
13. **Overpayment** (700 bill, 730 received): extra stays *unallocated* until the
    cashier records the customer's explicit choice (tip / change / leave).
14. **Hub replacement / restore** risks two active writers → writer generation
    number; cloud rejects events from the old generation.
15. **Device clocks** may be wrong → hub time is authoritative.
16. **Backups**: location not specified → encrypted daily backup to cloud when
    online + manual export to USB/SD; restore drill required before pilot.
17. **Provider links/APIs**: no official merchant deep-link documentation was
    obtained; V1 pay screen = amount + account + copy only.
18. **Distribution**: SMS build as direct APK (Weraje Ale route); standard build may
    go to Google Play later. Direct APK requires an update mechanism (reuse Weraje
    Ale's in-app updater pattern).

## 3. Recommended architecture (summary)

- **Local-first single writer.** The lobby tablet is the hub: Flutter app with an
  embedded HTTPS + WebSocket server and SQLite. Kitchen and payment phone are thin
  LAN clients. **Kitchen and lobby need no internet at all**; the lobby UI talks
  to the hub in-process, so it keeps running even if Wi-Fi fails.
- **Hub logic is a pure-Dart package** (`hub_core`) → the same code can run on a
  Windows/Linux PC as a fallback hub with no rewrite, if Spike A fails.
- **Pairing** by QR (pinned certificate fingerprint + one-time code), per-device
  keys, revocation; staff PIN separate (Argon2id, throttled, auto-lock).
- **Commands** with client-generated IDs, expected revision, one SQLite transaction
  for state + event + outbox; replay returns the stored result.
- **Cloud** (Laravel + PostgreSQL + Vue) only receives events (hub dials out),
  serves the public menu, relays guest orders with a 3-minute expiry and shows a
  read model with "last sync". The cloud never edits local financial records.
- **SMS**: Kotlin receiver parses at once with Weraje Ale's rules, stores only a
  structured event, sends it to the hub; cashier always confirms the match.

## 4. Decisions required from the owner

| ID | Decision | Recommendation |
|---|---|---|
| D-01 | Approve the architecture in this folder (Android hub first, PC fallback) | Approve |
| D-02 | Approve Spikes A, B, C before feature work | Approve A and C now; B when D-04 done |
| D-03 | Guest QR ordering unavailable when café internet is down (verbal fallback) | Accept |
| D-04 | Install for backend: PHP 8.4 + Composer + PostgreSQL 17 (≈ 300–400 MB download) **or** Docker Desktop (≈ 600 MB+ and needs WSL2) | Native PHP + PostgreSQL (lighter on this laptop) |
| D-05 | Allow waiters' own Android phones as extra POS clients in V1 | Yes, optional per restaurant |
| D-06 | Hardware for spikes: which 2 Android devices + SIM phone; buy nothing yet | Use existing phones/tablets |
| D-07 | Permission to copy Weraje Ale's parser, money helpers, SMS receiver pattern and TTS bridge into Bula (code only, no samples) | Yes |
| D-08 | May redacted Weraje Ale SMS samples be copied, or synthetic only? | Synthetic only; collect new Bula samples with consent |
| D-09 | Printers in V1? | No printer in V1; printable outage sheet PDF only |
| D-10 | Name an accountant for VAT/TOT, service charge, rounding, retention, tips | Needed before BULA-202 |
| D-11 | Hosting: small VPS (Linux, 2 vCPU / 2–4 GB) — provider and region | Decide before Phase 4 |
| D-12 | Domain name and brand identity | Before BULA-501 |
| D-13 | Subscription price and trial length | Before pilot; not needed for build |
| D-14 | Default business-day cut-off (04:00?) and session auto-timeout | 04:00; visit stays open until closed by staff |

## 5. Hosting and recurring cost estimate (to confirm — prices not checked today)

| Item | Estimate | Note |
|---|---|---|
| VPS for Laravel + PostgreSQL + Vue (pilot, 2–3 sites) | about US$6–20 / month | international VPS; an Ethiopian data centre may be preferred for latency/legal reasons — check |
| Domain | about US$10–20 / year | |
| Backups object storage | about US$1–5 / month | encrypted |
| TLS certificates | free (Let's Encrypt) | |
| Email/SMS to owners (password reset) | 0 initially | manual reset via provider admin |
| Google Play developer account | one-time US$25 | only if standard build goes to Play |
| Local hardware per café | existing devices; PC fallback only if Spike A fails | no purchase without approval |

No mandatory paid services. All figures are rough planning ranges from general
knowledge, not quotes.

## 6. Schedule (realistic, one developer with Claude)

| Phase | Content | Working days |
|---|---|---|
| 0 | this report + spikes A/C after approval | 3–5 (report done; spikes 3–4) |
| 1 | foundation, hub decision, design tokens, pairing, PIN | 8–11 |
| 2 | order → kitchen → bill → paid → closed, recovery | 8–10 |
| 3 | SMS, cash, tips | 8–10 |
| 4 | supplies, reports, backup, cloud API + sync | 9–12 |
| 5 | customer web, owner web, provider admin | 10–12 |
| 6 | polish, security, signed release, pilot | 9–14 + pilot weeks |

Total ≈ 55–75 working days before a paid launch, plus 2–4 weeks of pilot. Hardware
availability, slow internet downloads and pilot feedback can extend this.

## 7. Risk register (top)

| Risk | Impact | Mitigation |
|---|---|---|
| Android kills hub server | kitchen stops | Spike A; PC fallback with same code |
| Café routers: client isolation, DHCP changes | devices can't find hub | mDNS + last-known IP + manual IP; setup checklist |
| SMS format changes / spoofing | wrong or missed payments | verified rules only, cashier confirms, statement reconciliation |
| Fiscal non-compliance assumption | legal exposure for owners | labels "not a tax invoice", accountant review, fiscal ref field |
| Scope creep (inventory, accounting) | delay | V1 boundaries in 01 kept |
| Single developer bus factor | delay | docs, tests, contracts in repo |

## 8. Proposed next step

On approval of D-01, D-02, D-06 and D-07: start BULA-101 (skeleton + CI) and
BULA-102 (Spike A) only, then report the hub decision with measured numbers
before anything else.

## 9. What was not done / not verified

- No code built or run; no tests executed (neither Bula nor Weraje Ale).
- No physical device was connected; Android 17 server-socket behaviour unverified.
- Google Play SMS exception permission list not confirmed from the live page.
- Provider merchant/deep-link programmes not researched in official documents.
- Hosting prices are estimates, not quotes.
- Tax/fiscal interpretation is not legal advice.

## Sources checked in Phase 0
- Android local network permission: https://developer.android.com/privacy/local-network-permission
- Google Play SMS/Call Log policy: https://support.google.com/googleplay/android-developer/answer/10208820?hl=en and https://support.google.com/googleplay/android-developer/answer/9047303
- Starter packet sources listed in `docs/07_DECISIONS_AND_SOURCES.md` (not re-fetched).
