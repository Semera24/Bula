# Bula — review summary: BULA-102b hardening + BULA-103 prototype

Date: 19 December 2026. For independent review (ChatGPT). Written by the
developer agent; every result below names its evidence file. Nothing is
pushed to GitHub: the repository is public and the owner has not confirmed
visibility. Local commits: `8d5d342`, `46b8c59`, `93cb0c2`.

## 1. What the owner asked for this round

1. BULA-102b (review #2): fix F-2 (hub dies after a second crash) and F-7
   (readiness reported too early); Android compatibility matrix; soak and
   Samsung battery tests; power-cut behaviour; API 37 and older-image plans
   with sizes before any download; minSdk 26.
2. Then a change of approach: keep hardening running in the background and
   **start BULA-103 now** — an interactive Flutter UI prototype with demo
   data, English and Amharic, phones, tablets and web, run on the emulator
   with screenshots and a local web preview.

## 2. BULA-102b hardening — results

**F-7 readiness (done, tested).** The hub now says "ready" only after it
answers its own `/v1/health` over pinned TLS. Before that, data routes return
503 `not_ready`. The boot is recorded only after readiness. If the port is
busy or the self-check fails, nothing is recorded and the error is reported.
`hub_core`: 20/20 tests pass (4 new), `dart analyze --fatal-infos` clean.

**F-2 recovery (done, tested on 2 Android versions).**
- The hub runs in its own Android process (`:hub`).
- On a crash it exits cleanly and Android restarts it after 1, 4 or 16 s.
- After 3 failures in 10 minutes it stops trying and shows a "Bula hub
  stopped" alert. Only a manual Start/Restart clears this (crash-loop guard).
- The root cause of old F-2: a second crash within about 60 s made Android
  hold the process for about 5 minutes without restarting it. Fixed.

| Test | Emulator API 34 | Galaxy A36, Android 17 |
|---|---|---|
| One hub crash → back | 7.5 s | 1.7 s |
| Two crashes 10–13 s apart (old F-2) | 2.7 s / 5.8 s (before fix: never) | 1.6 s / 5.0 s |
| Screen crash, hub keeps answering | 20/20 | 20/20 |
| 3 failures → halt + alert | yes | yes |
| Manual restart after halt | 2.0 s | 1.0 s |
| Start failure ×3 (port error) → halt | yes | yes |
| Force-stop | not recovered by itself; opening the app recovers | not recovered by itself (381 s); opening the app → ready ~1 s |
| Watchdog while the app is on screen | rerun needed (first result invalid) | ready 14.1 s |

Evidence: `docs/spikes/bula-102b/emulator/` and `docs/spikes/bula-102b/a36/`.
We do **not** claim that any watchdog recovers from a force-stop (D-19).

**Soak test: NOT valid yet.** The 2-hour Samsung "Optimised" soak was paced
at one order every 5 s. Twice the USB connection from the PC to the phone
dropped, and the load test lost its link to the hub:

- First drop: about 34 minutes in.
- Second drop: between 20:05 and 20:21.

Up to the first drop: 400/1440 orders, p95 about 22 ms, 0 failed. After the
link was restored: 700 orders, 6 failed during the outage. The hub process
stayed the same and stayed ready throughout (checked directly). So the fault is
the test link, not the hub. Details: `a36/soak_optimised_INTERRUPTED.md`. The
soak must be repeated with a link that re-checks itself, or over a private
Wi-Fi network. The Unrestricted comparison has not been run.

**Still open in BULA-102b:** alarm-watchdog tests, the emulator
watchdog rerun, a valid soak (Optimised and Unrestricted), and the full
BULA-102b report. Power cut: the owner must unlock the hub phone after a
reboot (accepted). The hub was ready 24 s after unlock (BULA-102 evidence).

**Compatibility matrix:** `docs/ANDROID_COMPATIBILITY_MATRIX.md`. Only API 34
(emulator) and API 37 (A36) are marked verified, and only for what was
measured. Everything else is "not tested". Builds use minSdk 26, target 36,
and ARM64, ARM32 and x86_64.

**Downloads waiting for approval (nothing downloaded):**
- API 37 platform: 67.3 MB (128.4 MB with build tools).
- Older emulator images: first batch (Android 8.0, 12 and 15) 4,190.3 MB;
  all five 7,188.4 MB.

## 3. BULA-103 interactive prototype — results

`apps/prototype/` (Flutter). It has 11 screens plus a home screen listing them
all:

- restaurant setup
- staff PIN login
- waiter tables
- POS ordering
- kitchen display
- cashier and reconciliation
- waiter tips
- supplies and expenses
- owner dashboard
- guest QR menu (web)
- owner web admin

**Works with demo data:**
- Order → kitchen: the POS sends the order; the kitchen moves it New →
  Preparing → Ready → Served; the waiter's table shows "Food ready".
- Payment by telebirr, CBE Birr, CBE transfer, M-PESA or cash, matched to a
  synthetic `DEMO-…` reference.
- Guest QR ordering and "call waiter".
- Tips and pay-out; stock receiving and expenses.

**Design rules kept:**
- Demo data sits behind a `RestaurantRepository` interface (`lib/demo/` vs
  `lib/domain/`). The real hub can replace it in one place.
- Money is integer santim; prices include 15% VAT, plus a 10% service charge.

**Checks:**
- `flutter analyze` clean. 5 widget tests pass: every screen renders without
  layout errors at phone (390×844) and desktop (1280×800) size, in both
  languages, and the POS → kitchen flow works.
- Run on the API 34 emulator: 29 screenshots, phone and tablet, English and
  Amharic (`docs/prototype/screenshots/`).
- Web preview on `127.0.0.1:8090`, this PC only.

**Known limits:**
- Food pictures are painted placeholders by owner decision (D-20).
- The Amharic text is a first draft and needs a native speaker's review.
- Nothing is saved; a restart resets the demo.
- The web build uses the browser's fonts; production must bundle its own so
  it works offline.
- The QR in the admin preview is decorative and does not scan.
- Screenshots are from the emulator, not the A36.

Run instructions: `docs/prototype/README.md`.

## 4. Questions for the reviewer / owner

1. Approve the API 37 platform download (67.3 MB) to test
   `ACCESS_LOCAL_NETWORK`?
2. Approve the first batch of older emulator images (4,190.3 MB), or a
   smaller set?
3. Who can review the Amharic text?
4. After the prototype, the next step is either:
   - BULA-104 (SQLite journal and real data behind the same interface), or
   - more prototype polish from owner feedback?
5. A valid soak needs a stable link. Should the next attempt use the USB link
   with automatic re-connection, or wait for a private Wi-Fi network (also
   the mandatory production gate)?

## 5. Files to read

- This summary: `docs/spikes/BULA-102b_103_REVIEW_SUMMARY.md`
- Matrix: `docs/ANDROID_COMPATIBILITY_MATRIX.md`
- Architecture revision 2: `docs/phase0/02_ARCHITECTURE_AND_SYNC.md` §9
- Decisions D-15..D-20: `docs/07_DECISIONS_AND_SOURCES.md`
- Evidence: `docs/spikes/bula-102b/`
- Prototype: `docs/prototype/README.md` and `docs/prototype/screenshots/`
- Progress journal: `docs/PROGRESS.md`
