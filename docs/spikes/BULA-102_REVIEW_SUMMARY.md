# Bula — BULA-101/102 results summary for independent review

Date: 19 Dec 2026. Full report: `docs/spikes/BULA-101_102_REPORT.md`. Raw evidence:
`docs/spikes/bula-102/` (emulator) and `docs/spikes/bula-102/a36/` (phone). All work is
committed **locally only**. Nothing has been pushed, because the GitHub repository is
public and its visibility is not yet decided, so the reviewer cannot see these files on
GitHub. This summary is self-contained.

## 1. What was done
**Phase 0 rev 1.** All 14 review corrections were written into the design docs:
- **Local network permission:** the hub needs it too.
- **Idempotency:** auth is checked before any cached reply, and each command ID is bound to device, actor, tenant and payload hash.
- **Guest orders:** the acceptance deadline is separate from the ACK timeout, with an `unknown_awaiting_hub` state that reconciles later, so no false "expired".
- **Writer generation:** part of event identity, with a hub replacement procedure.
- **SMS:** no SMS body stored in any mode.
- **Play policy:** text corrected.
- **Merchant destination:** an owner-approved field, encrypted.
- **Tax:** historical tax profiles, bill revisions and fiscal references.
- **Purchases:** purchase, receipt and supplier payment kept separate.
- **Kitchen and refunds:** partial kitchen quantities, refund and reversal rules.
- **Streams:** role-scoped.
- **Spike B:** networking fixed.
- **Security checks:** on both hosts.
- **Repository:** public-repo rule; dependency verification.

**BULA-101 (skeleton).**
- `packages/hub_core`, pure Dart:
  - Command pipeline: authenticate → authorise → idempotency → revision → decide → durable commit → event.
  - Journal: append-only, fsync on every commit, torn-tail recovery. Spike storage only; SQLite arrives in BULA-104.
  - HTTPS server with an exact certificate pin, plus a WebSocket event stream.
  - Client that retries with the same command ID and resumes the stream from its last seq.
  - 15 tests.
- `apps/staff`: Flutter skeleton with one widget test.
- `scripts/check.ps1`: format, analyze, tests, and a rule that hub_core never imports Flutter. ALL CHECKS PASSED.
- Everything was resolved offline from the local package cache; nothing was installed or downloaded.

**BULA-102 (disposable spike).**
- Android app: hub in a foreground service (`specialUse`), restart on boot and on app update.
- Desktop hub using the same code.
- Load client and a TCP proxy that cuts connections.
- Fault scripts.
- Test = 500 commands, with 10% of replies dropped and 5% of commands resent on purpose. Pass = exactly 500 committed, money totals equal, every duplicate explained, and all 500 events received in order.

## 2. Results
| Environment | Runs | Lost / double effects | p95 latency |
|---|---|---|---|
| Emulator (Android 14), in-device and PC | ~19 runs | 0 / 0 | 75–342 ms |
| Windows desktop hub (fallback), PC and emulator clients | 2 runs | 0 / 0 | 9 / 90 ms |
| **Galaxy A36, Android 17, over USB** | 8 runs | 0 / 0 | 9.6–34 ms; disk commit p95 1.4 ms |
| **A36 hub ↔ PC over real Wi-Fi** (public library network, internet ON) | 1 run | 0 / 0 | 384 ms (busy network; ping 86–554 ms) |

Totals: about 15,000 commands across all runs, **none lost and none applied twice**.

| Fault | Result |
|---|---|
| Connections cut twice for 4 s (proxy) | PASS on emulator and A36. Stream resumed; replies lost in the cuts were retried and returned the stored result |
| Process crash, first time | PASS. A36 serving again in 1.3 s (emulator 2.4 s) |
| **Second crash with the app screen visible** | **FAIL** on emulator and A36. Android's "app has stopped" dialog holds the dead process; hub unreachable (5 min on the emulator, then never restarted) |
| App update | PASS (restart on `MY_PACKAGE_REPLACED`) |
| Reboot | PASS, no data lost. But on a **PIN-locked phone the hub cannot start until the first unlock**; it was up about 24 s after unlock. Emulator: about 58 s of Android boot-broadcast delay |
| Screen off and locked / forced Doze | PASS (A36 and emulator) |
| Desktop hub hard kill | PASS, journal recovered |

## 3. Findings needing decisions or fixes
- **F-1** The WebSocket stream drops under load (code 1001). Resume-from-seq fixed the data path; it becomes a mandatory part of the client library.
- **F-2** Repeated crash = hub down. Proposed: hub in its own Android process, a watchdog that restarts a stopped hub, and "Hub stopped — tap to restart" shown on clients.
- **F-3** After a power cut, a PIN-locked tablet must be unlocked before the hub runs. Options: accept it, with a paper outage sheet until unlock; or use Direct Boot (starts before unlock, but weaker protection for data at rest). **Owner decision needed.**
- **F-4** Dart's TLS server can't use a non-exportable Android Keystore key. Proposed: generate the key in software and store it encrypted under a Keystore key (DPAPI on Windows).
- **F-5** `--dart-define` values end up inside the APK, so they must never carry secrets.
- **F-6** Measure on profile/release builds only.
- **F-7** A boot record is written before the port is bound (cosmetic).

## 4. Still not verified
1. **Private Wi-Fi with no internet, two devices.** The owner has no second Android device; deferred to the first pilot café, or whenever a device or router is available.
2. **API 37 target** (`ACCESS_LOCAL_NETWORK` grant, deny, revoke on hub and client). Needs the SDK platform 37 download, which needs approval.
3. **Samsung battery setting "Optimised"** vs "Unrestricted".
4. **2-hour soak.**
5. **Production key storage, encrypted database, backup/restore drill** (BULA-104/105).

## 5. Current recommendation
Keep **Android lobby hub first**. On real hardware it was fast (p95 ≤ 34 ms locally) and never lost or doubled a command under cuts, crashes, Doze or reboot. Its weak points (F-2, F-3) have known fixes. The **Windows PC fallback works with the same code** if pilots show otherwise. Before the hub decision is final, items 1–4 in §4 must pass.

## 6. Proposed next steps (each needs owner approval)
| Step | What | Needs |
|---|---|---|
| A | **BULA-102b hardening in the spike**: F-2 (separate `:hub` process + watchdog), retest the double crash; F-7; 2-hour soak on the A36 over USB; Samsung battery "Optimised" test | approval only |
| B | **API 37 gate**: download SDK platform 37 (size shown before download), target 37, test the permission on the A36 | approval to download |
| C | **BULA-103 design tokens + 7 prototype screens** (Amharic/English), owner picks the visual identity | review of this summary |
| D | **BULA-104 hub_core on SQLite (Drift)** + migrations + encryption choice (F-4) | review + package download approval |
| E | Two-device private Wi-Fi gate at the first pilot café | hardware/site |

Decisions requested: F-3 (Direct Boot or unlock after power cut); approve A and B; whether C/D may start before the Wi-Fi gate (E); repository visibility before any push.
