# Bula backup and disaster recovery

Status: **design only. Nothing in this file is built yet.** It answers ChatGPT review 03, QA-002. The prototype's Backup & recovery screen says "Never backed up / Not tested", and that is true. Bula has no backup today. In the BULA-103 prototype all data lives in memory and is lost when the app closes.

Built in: BULA-104 (storage and journal), BULA-402 (backup, restore and drill), BULA-403 (off-device copy).

## 1. What we protect against

| Event | Example | Protection |
|---|---|---|
| App or phone crash | battery dies mid-order | transactional SQLite journal; replay on boot (BULA-104/203) |
| Hub phone lost, stolen or broken | dropped in water | local snapshot on another device or SD card, plus an off-device copy, then restore on a replacement |
| Storage corruption | bad flash, full disk | integrity check on every snapshot; keep earlier versions; free-space check before writing |
| Human error | wrong delete, bad price change | audit journal plus restore to a point (owner only) |
| Malicious staff | wipes data | owner-only restore; encrypted backup; separate recovery key |

**Cloud sync is not backup.** Sync copies the current state, mistakes included. A backup is a versioned, verified, encrypted copy that can be restored.

## 2. Targets (proposed; the owner approves them for the pilot)

| Target | Value | Note |
|---|---|---|
| Local snapshot | hourly during opening hours, plus one at close | taken through SQLite's backup API at a consistent revision; never a raw copy of a live file with WAL outstanding |
| Off-device copy | daily, whenever the internet is up | encrypted before upload; verified after upload |
| RPO, local | ≤ 1 hour | |
| RPO, off-device | ≤ 24 hours | only when the internet and the upload succeeded; the screen shows the real age |
| RTO | ≤ 2 hours on a tested replacement device | |
| Retention | 30 rotating versions (example) | separate from financial record retention, which is to be agreed with the accountant |

The screen shows the real age of each backup and the possible loss window. It never promises a target it is not meeting.

## 3. Contents and security

**Each snapshot holds:**
- orders;
- immutable receipts and allocations;
- tips and payouts;
- expenses and inventory;
- the audit journal;
- configuration, including tax snapshots;
- de-duplication state;
- sync cursors.

**The manifest records:** schema version, restaurant id, revision, creation time, a SHA-256 digest, and the authenticated encryption parameters.

**Never included:**
- raw SMS bodies;
- account balances;
- plaintext credentials;
- private device keys.

**Encryption:** authenticated encryption, such as AES-GCM or XChaCha20-Poly1305 (final choice in BULA-104). The key is wrapped by a **recovery key** that only the owner holds, printed or written down. Bula never stores it in the clear and never sends it to the cloud.

**Unlock after boot:** the owner unlocks after a reboot. We will **not** weaken the encrypted storage just to skip that unlock (review 03 instruction).

## 4. Restore procedure (owner only)

1. The owner signs in again (re-authentication).
2. Pick a verified backup. Its recovery point and age are shown.
3. Check the manifest: restaurant, schema, digest, decryption with the recovery key.
4. Check free space; keep a rollback copy of the current database.
5. Stop writes and fence the old hub. The hub generation rotates and every device must re-pair.
6. Activate the restored database atomically.
7. Reconcile anything newer that survives, such as payment events still queued on the payment phone, using their original ids. Idempotency turns duplicates into no-ops.
8. Any acknowledged transaction newer than the backup that cannot be recovered is listed for manual reconciliation. It is never hidden.
9. Self-check: record counts, totals per day, audit chain continuity. Only then reopen service.
10. Write an audit entry for the restore.

There are no automatic dual hubs. After a restore, the old hub is refused by generation fencing.

## 5. Acceptance tests (BULA-402)

- Restore a synthetic dataset on a clean replacement device; totals are identical.
- Wrong recovery key, corrupted file, truncated file, schema mismatch.
- Interrupted backup; interrupted restore (primary not overwritten).
- Storage full; offline cloud; stale backup warning.
- Revoked old hub refused after restore.
- Duplicate payment replay after restore → a single effect.
- Audit continuity; recovery time measured and recorded.
- Subscription lapse still allows reading, exporting and recovering history (no destructive lockout).

## 6. What exists now (truthful)

| Item | State |
|---|---|
| Prototype data | in memory only, lost when the app closes |
| BULA-102 spike hub | file journal with fsync, for spike measurements only. Not a backup. Not encrypted. |
| BULA-104 SQLite store | transactional, can be encrypted with a key (tested), integrity-checked on open. Key custody and backups still not built. Not a backup. |
| Backup UI | owner-only screen showing "Never" and "Not tested"; buttons disabled |
| Restore drill | not done |
