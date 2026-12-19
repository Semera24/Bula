# Android compatibility matrix

Status of 19 December 2026 (BULA-102b). **Rule:** a cell says *Verified* only
when a test on that Android version produced the evidence named in the cell.
Everything else is *Not tested* (or *Expected*, where Android's documented
behaviour predicts the result but nothing here measured it). The waiter,
kitchen, SMS-receiver and TTS roles do not exist yet as code; only the hub
spike (`tools/spikes/hub_lan`) and the staff skeleton (`apps/staff`) do.

Build settings verified with Flutter 3.50.3 / Dart 3.14.3, AGP 9.3.1, Kotlin
2.4.20, Gradle 9.5.0, JDK 21 (profile builds, 19 Dec 2026):
`minSdk 26`, `compileSdk 36`, `targetSdk 36`, ABIs `arm64-v8a`,
`armeabi-v7a`, `x86_64` (`aapt2 dump badging` on both APKs). Target/compile 37
waits for the platform-37 download (§4). `hub_core` and `crypto` are pure Dart
(no native libraries), so they add no ABI limits; the staff app has no plugins yet.

Devices available: Android emulator API 34 (x86_64, Google APIs Play Store
image, already installed) and one Samsung Galaxy A36 5G on Android 17 / API 37
(One UI; the owner's phone, screen lock with PIN). No
second physical device, no Tecno, Infinix or Xiaomi device.

## 1. Matrix

Legend: **V** verified (evidence in brackets) · **NT** not tested · **E**
expected from Android documentation, not measured · **n/a** role not built yet.
Evidence paths are under `docs/spikes/`.

| Android (API) | Application installation | Waiter mode | Kitchen mode | Hub mode | SMS receiver mode | Local networking | TTS | Background service | Permission requirements | Test evidence | Known limitations |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 8.0 (26), 8.1 (27) — legacy | NT. Builds with minSdk 26 (V, badging) | n/a | n/a | NT; not recommended for a hub | n/a; not recommended | NT | n/a | NT. E: FGS may start from background; no FGS type needed | E: no runtime notification permission; no exact-alarm permission | none | Old WebView/TLS stacks, no security updates. Image sizes in §3 |
| 9 (28) — legacy | NT | n/a | n/a | NT; not recommended | n/a; not recommended | NT. E: cleartext blocked by default (we use TLS anyway) | n/a | NT | E: FOREGROUND_SERVICE permission required (declared) | none | No security updates |
| 10 (29) | NT | n/a | n/a | NT | n/a | NT | n/a | NT | E: background activity starts blocked | none | |
| 11 (30) | NT | n/a | n/a | NT | n/a | NT | n/a | NT | E: package visibility rules | none | |
| 12 / 12L (31/32) | NT | n/a | n/a | NT; minimum recommended hub | n/a; minimum recommended | NT | n/a | NT. E: FGS start from background refused without an exemption; exact alarm is an exemption | E: SCHEDULE_EXACT_ALARM granted at install on 31–32 | none | |
| 13 (33) | NT | n/a | n/a | NT | n/a | NT | n/a | NT | E: POST_NOTIFICATIONS runtime permission | none | |
| 14 (34) | **V** (emulator: install, update with MY_PACKAGE_REPLACED restart) | n/a | n/a | **V** emulator only: see §2 | n/a | **V** loopback + emulator NAT (BULA-102) | n/a | **V** FGS specialUse in `:hub`; crash recovery; crash-loop halt; UI watchdog; background FGS start refused (§2) | **V** POST_NOTIFICATIONS needed for the halt alert; SCHEDULE_EXACT_ALARM denied by default (app-op `default`) | `bula-102/`, `bula-102b/emulator/` | Emulator, not a phone: no OEM battery manager |
| 15 (35) | NT | n/a | n/a | NT | n/a | NT | n/a | NT. E: BOOT_COMPLETED may not start some FGS types | NT | none | Image 1,738.8 MB (§3) |
| 16 (36) | NT | n/a | n/a | NT | n/a | NT | n/a | NT | NT | none | Image 1,895.4 MB (§3) |
| 17 (37) | **V** (A36: install, update restart) | n/a | n/a | **V** A36 at targetSdk 36: see §2 | n/a | **V** USB loopback; preliminary public Wi-Fi run (BULA-102 §9). Private Wi-Fi without internet: **pending (mandatory gate)** | n/a | **V** A36: see §2 | **V** at target 36: POST_NOTIFICATIONS; SCHEDULE_EXACT_ALARM denied by default. **NT** at target 37: ACCESS_LOCAL_NETWORK (needs platform 37, §4) | `bula-102/a36/`, `bula-102b/a36/` | Samsung only; app at target 36, so Android 17 local-network enforcement not active yet |

OEM coverage: Samsung (One UI, Android 17) **V** for the items above. Tecno
(HiOS), Infinix (XOS), Xiaomi (HyperOS): **NT**, no device available. These
OEMs are known for aggressive background killing; they must be tested before
a café uses one as a hub.

## 2. Hub-mode results per version (BULA-102b)

Filled from the evidence files; times are from the PC clock.

| Test | API 34 emulator | API 37 Galaxy A36 |
|---|---|---|
| Hub in its own process | V (`emulator/01_start.log`) | V (`a36/01_start.log`) |
| One hub crash → back (Android START_STICKY) | V 7.5 s (`emulator/02`) | V 1.7 s (`a36/02`) |
| Two hub crashes, 10–13 s apart (old F-2) | V 2.7 s and 5.8 s (`emulator/04`); before the fix: not restarted after 7 min (`emulator/03`) | V 1.6 s and 5.0 s (`a36/05`) |
| Screen process crash, hub keeps answering | V 20/20 polls (`emulator/05`) | V 20/20 polls (`a36/06`) |
| 3 failures in 10 min → halt + alert, no auto restart | V (`emulator/06`) | V (`a36/03`) |
| Restart hub button after halt | V 2.0 s, real tap (`emulator/07`) | V 1.0 s via owner start intent (`a36/04`); tap not possible, phone PIN-locked |
| Dart start failure ×3 (bind error) → halt | V (`emulator/08`) | V (`a36/07`) |
| Force-stop: no recovery by itself; opening the app recovers | PENDING | PENDING |
| UI watchdog (screen in front) | PENDING | NT (needs the phone unlocked by the owner) |
| UI watchdog in background | V refused: ForegroundServiceStartNotAllowedException (`emulator/03`) | NT |
| Alarm watchdog, exact alarms denied (default) | PENDING | PENDING |
| Alarm watchdog, exact alarms granted | PENDING | PENDING |
| Reboot with PIN → hub after first unlock | NT this round (BULA-102: 58 s after boot, emulator) | V BULA-102: ready 24 s after unlock (`bula-102/a36/11_reboot_pin_locked.log`) |
| 2-hour soak, battery Optimised | n/a | PENDING |
| Battery Unrestricted comparison | n/a | PENDING |

## 3. Additional emulator images (proposal — nothing downloaded)

Sizes are the download sizes listed in Google's SDK repository index
(`sys-img/google_apis/sys-img2-*.xml`, fetched 19 Dec 2026), Windows host.
Installed size on disk is larger (roughly 2–3×).

| Image | Why | Download |
|---|---|---|
| `system-images;android-26;google_apis;x86_64` | Oldest supported version (minSdk) | 980.7 MB |
| `system-images;android-28;google_apis;x86_64` | Android 9, second legacy version | 1,102.7 MB |
| `system-images;android-31;google_apis;x86_64` | Android 12: background FGS rules start; recommended hub minimum | 1,470.8 MB |
| `system-images;android-35;google_apis;x86_64` | Android 15 BOOT_COMPLETED/FGS changes | 1,738.8 MB |
| `system-images;android-36;google_apis;x86_64` | Android 16, current Flutter default target | 1,895.4 MB |
| Optional: `android-29`, `android-30`, `android-33` google_apis x86_64 | Fill gaps | 1,314.7 / 1,438.2 / 1,707.9 MB |
| Not needed: an API 37 image | The A36 is a physical API 37 device | (2,143.9 MB) |

Suggested first batch: 26 + 31 + 35 = **4,190.3 MB**. All five main
images: **7,188.4 MB**. Smaller x86 (32-bit) images exist for 26 (805.1 MB)
and 28 (994.4 MB) if download size matters more than matching the x86_64 host.

## 4. API 37 SDK download plan (proposal — nothing downloaded)

| Package | Needed for | Download |
|---|---|---|
| `platforms;android-37.0` (rev 2) | compileSdk 37 / targetSdk 37 | 67.3 MB |
| `build-tools;37.0.0` | Only if AGP asks for it; AGP 9.3.1 currently builds with 36.0.0 | 61.1 MB |

Minimum: **67.3 MB** (platform only). With build tools: **128.4 MB**.
Newer `android-37.1` (67.5 MB) and `android-37.2` (68.1 MB) platforms exist;
37.0 is enough for `targetSdk 37` and `ACCESS_LOCAL_NETWORK`. No API 37
emulator image is needed. After approval: install, raise compile/target to
37 in the spike, then test `ACCESS_LOCAL_NETWORK` granted / denied / revoked
on the A36 as server, and as client against the desktop hub.
