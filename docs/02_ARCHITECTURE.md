# System architecture — proposed for Phase 0 validation

## Architecture
- Flutter Android staff app, role-specific lobby/cashier and kitchen modes from one codebase; Kotlin SMS module/companion configuration; responsive customer web app and owner web dashboard.
- Recommended cloud: Laravel API + PostgreSQL, Vue web apps, same backend for tenant/auth/catalog/reporting. No Firebase dependency required. Choose libraries only after environment verification.
- Local authority: one restaurant hub, ideally lobby Android tablet running visible, dedicated, powered kiosk-mode app with tested local API and SQLite/Drift transaction store. Kitchen and payment device pair securely over LAN. Do not assume Android background server survives; prove screen lock, restart, battery/OS behavior and recovery. If unreliable, propose an inexpensive dedicated local host (existing PC/router-capable device only if tested) and seek approval. Do not purchase hardware or silently weaken offline requirements.
- Cloud provides public menu, temporary guest session relay and owner reporting. Cloud order requests become accepted only after hub validates and commits. Cloud cannot directly mutate authoritative local financial records; owner operational commands go to hub for acknowledgement. Cloud dashboard is a synchronized read model; show last sync and pending updates.
- Local staff operations (order, kitchen, cash/payment entry, supply receipts, local report) continue with WAN down but LAN working. Customer public web direct submission unavailable or clearly pending when hub unreachable; expire pending requests before kitchen processing and prevent stale orders after reconnection. Never tell customer order accepted unless acknowledged. Customer ordering fallback is verbal. If LAN/host fails, show explicit disconnected state; do not create false confirmations. One device can run host and lobby offline; queue only explicitly pending commands with stable ID, and require staff review if they become stale. Paper contingency for host failure.
- Test with physical devices and real router; isolate guest Wi-Fi from staff network, don't expose hub port to public internet. Use secure authenticated pairing and transport including on LAN (validate certificate/device trust strategy), revoke lost devices.

## Sync contract
Single writer per business branch (local hub); global UUIDs; local DB commit transaction writes domain state + durable outbox event. Each command has tenant, device, actor, client request ID, session, expected entity revision, operation, payload and timestamps. Hub atomically deduplicates, validates permission/version/states and returns persisted result. Sequence events per hub, store cloud checkpoint, idempotent ACK and retry backoff. Ordering and conflict resolution explicit: never last-write-wins financial records; reject stale edits with fresh state. Cloud-to-hub commands signed/authenticated and scoped, no direct DB edits. Device status and last successful sync shown.
Hub reboot: recover outbox and pending state, re-pair as necessary; one active writer generation, backup/restore prevents duplicate old hub. Decide initial pairing mechanism and secure bootstrap in Phase 0.

## Security
Enforce tenant and role authorization server-side and hub-side; least privilege, rate limits, no guessable public session IDs. Owner MFA on web where feasible; staff PIN salted strong KDF, attempt throttling and auto-lock. Passwords never stored in plaintext. Short-lived guest tokens. Reject stale/wrong-tenant requests. Use TLS for public web and secure LAN. No raw SMS, balances, PINs, OTPs or secrets in cloud/logs. Encrypt backup and use OS-protected keys; test recovery before launch. Handle merchant settings changes with owner reauthentication, audit, and review before effective; no customer payment redirects from arbitrary unverified URLs.
Privacy: minimal customer data, no account needed, optional notes; no data sharing for advertising. Define retention and deletion policy, financial preservation, opt-in SMS. Unparsed messages: local, redacted diagnostic metadata only; no balance or unrelated text. Capture consent and allow disabling.
Subscriptions: backend tenant entitlement with signed time-limited offline grace; log expiry; preserve history/export and predictable non-destructive restrictions. No billing integration first. Support data access narrowly scoped and audited.

## Build layout suggestion
apps/staff_flutter, apps/customer_web, apps/owner_web, services/api, shared/contracts, docs, tests, samples/sanitized. Native Kotlin code in staff Android module or controlled companion build. Use separate dev/staging/prod configuration; no secrets in git. Backend local development may run on existing Windows workstation; production hosting plan and cost require owner approval.

## Phase 0 demonstrations (small disposable spikes only after approval)
A: two Android devices on LAN with WAN disconnected, submit/ack/update order, reboot host and recover.
B: public web -> cloud -> host -> ACK, WAN outage, stale request expiration.
C: SMS receiver on physical SIM device, permission and deduplication, secure event transfer.
Decide hub strategy before feature development. No reliance on permanent foreground service without justified OS-compliant design.
