# hub_core

Pure-Dart core of the Bula local hub (BULA-101/102 stage).

- `CommandProcessor`: authorise → idempotency (bound to device/actor/tenant/payload hash) → revision check → apply → durable commit.
- `Journal`: append-only, fsync-per-commit JSON-lines log. **Spike storage only**; replaced by SQLite (Drift) in BULA-104.
- `LanServer` / `LanClient`: HTTPS (pinned certificate) + WebSocket event stream.

No Flutter imports are allowed in `lib/` so it compiles with `dart compile exe` for the desktop fallback hub.

```powershell
dart pub get --offline
dart analyze
dart test
```
