# Bula Phase 0 — Threat model (STRIDE, V1)

Assets: sales/payment/tip/cash records, staff PINs, owner web credentials, merchant
account settings, hub signing keys, device keys, customer session tokens, backups.

| # | Threat | Where | Mitigation | Test |
|---|---|---|---|---|
| S1 | Customer orders for another table by editing the URL | guest web | static QR identifies table only; ordering needs the per-visit code; token bound to session; server checks | T01 |
| S2 | Brute-forcing session codes | cloud | 5 attempts/min per table & IP, code expires with visit, alphabet w/o ambiguous chars | T01 |
| S3 | Rogue device joins the hub | LAN | one-time pairing code (5 min) shown only on hub to manager; pinned TLS; per-device key; revoke | T10 |
| S4 | Staff uses another person's PIN / shoulder surfing | lobby | Argon2id hashes, throttling, auto-lock, per-action actor log; manager approval for discounts/refunds | T07 |
| T1 | Editing amounts after the fact | hub DB | append-only financial tables, reversals only, audit_events, hash-chained events (`prev_hash`) for tamper evidence | T05/T10 |
| T2 | Fake SMS (spoofed sender) | payment phone | sender allow-list per provider, no auto-allocation, high-value review, statement reconciliation report | T05 |
| T3 | Replayed commands / SMS | LAN, cloud | command_id idempotency; dedupe_key unique; signed cloud items with expiry | T04/T05 |
| T4 | Changing merchant account so customers pay someone else | owner web / hub | owner re-auth + MFA, change pending until hub ACK, audit, alert banner for 24 h on all staff devices | T10 |
| R1 | Waiter denies taking cash | lobby | actor+device on every command; cash count variance needs note | T07 |
| I1 | Cloud leaks another tenant's data | cloud | tenant_id on every query via global scope + PostgreSQL row-level security as second line; tests per endpoint | T10 |
| I2 | SMS content / balance leaks | phone, logs, cloud | no raw body stored or synced (§04); log lint rule forbidding body variables; balance never parsed | T06 |
| I3 | Kitchen sees money | kitchen app | role-scoped event stream (kitchen gets no payment events) | T10 |
| I4 | Lost tablet | device | Android screen lock + app PIN; DB encrypted (SQLCipher or Android Keystore-wrapped key — decide in BULA-101); remote revoke | T10 |
| I5 | Backup stolen | cloud/USB | AES-256-GCM, key held by owner (recovery phrase) + hub; restore drill | T10 |
| D1 | Guest spam floods kitchen | cloud | rate limits per token/table; max open guest requests per session; waiter accept option | T01 |
| D2 | Internet loss | all | local-first design (02 §2.3) | T04 |
| E1 | Waiter reaches cashier/owner screens | lobby | role checks in hub_core (not just UI) | T10 |
| E2 | Platform operator browses restaurant finances | cloud | support access requires owner-granted, time-limited ticket; logged | T10 |

Residual risks to accept or address: Android OS kills the hub (Spike A),
customers on guest Wi-Fi when isolation is not configured by the café, sender
spoofing on some networks, owner losing backup key.
