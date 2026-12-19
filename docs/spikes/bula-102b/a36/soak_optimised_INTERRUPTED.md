# A36 soak (Optimised, 120 min): interrupted by the test link, not a valid result

Run started 2026-12-19 18:46 (PC time), 1 order every 5 s, screen off,
`dumpsys battery unplug`, Samsung battery mode "Optimised" (not allowlisted).

What the files show:

- `soak_optimised.txt`: 400 of 1440 orders by t=2020 s, p95 about 22 ms,
  failed=0. Then no further progress lines after 19:19:57.
- `soak_optimised_samples.log`: `ready=True` up to the 16:21:52 sample (phone
  log clock, UTC), then `health=NONE` from 16:26:58.
- At 19:43 the PC's `adb forward --list` no longer held the A36 forward
  `tcp:18443` (only the emulator's forward was left). The load client and the
  health probe both reach the hub only through that forward.
- At 19:43 a fresh forward on `tcp:18446` returned
  `{"ok":true,"seq":5856,"boot_count":15,"ready":true}`. Hub process ID was
  7174 in every sample, and boot_count stayed 15. So the hub process was not
  killed or restarted during the run.

Conclusion: the PC-to-phone USB forward was dropped about 34 minutes in.
The cause is not established: a USB link reset is the usual cause of a dropped
forward. That broke the test harness, not the hub. This run is therefore
**not** a valid 2-hour soak, and the matrix row stays PENDING.

The forward was put back at 19:44 so the script can finish and run its
cleanup (battery reset, allowlist entry removed). Anything recorded after
19:44 is a resumed run and is reported separately from the first 34 minutes.

Next run: have the script re-check `adb forward --list` at every sample, re-add
the forward and log each re-add, or run the load over Wi-Fi when a private
network is available (the mandatory production gate).
