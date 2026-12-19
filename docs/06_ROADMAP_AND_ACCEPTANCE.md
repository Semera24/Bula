# Development roadmap and acceptance
Estimates are planning ranges, not promises; one developer using Claude, real pilot and hardware testing may extend timeline. Do not launch before gates pass.

| Phase | Deliverables / task IDs | Gate |
|---|---|---|
| 0 — 3–5 days | BULA-000 audit, architecture, ERD, UI wireframes, risk register, implementation estimates; plan test spikes | approve architecture and dependencies, no production code |
| 1 — 5–9 days | BULA-101 Flutter shell/local DB, multilingual design, users/PIN, devices, tables, menu; BULA-102 hub LAN spike and secure pairing | local host/kitchen connectivity proven with WAN off; zero unauthorized roles |
| 2 — 7–12 days | BULA-201 table visits, waiter order, kitchen tickets, item status/reject/return, timings; BULA-202 bill/manual payments, partial pay | full in-person order to served/paid/closed, reboot and retry tested |
| 3 — 7–12 days | BULA-301 reviewed Weraje Ale native SMS and parsers, dedup/matching; BULA-302 shifts, cash and tips | physical SIM tests, ledger balanced, payment replay safe |
| 4 — 7–12 days | BULA-401 supply receipts/purchases, expense categories/proof, local reports/exports and backup; BULA-402 cloud tenant/API/idempotent sync | no double expense, backup restored and cloud report matches local |
| 5 — 8–15 days | BULA-501 guest web menu QR/code, order ACK, request waiter/bill, pay/tip; BULA-502 owner dashboard and provider admin, subscription | QR end-to-end online, host unreachable behavior correct, tenant isolation |
| 6 — 7–14+ days | BULA-601 bilingual polish, reliability/security, actual hardware, 2–3 pilot sites; BULA-602 legal/distribution review, signed release and support guide | owner approves pilot evidence and release checklist |

Cloud protocol/hub contract design in Phase 0 and test early before local schema freezes. SMS spike can be planned during Phase 0 and validated early; no forced dependency upgrades. Implement after owner approval. No need for dedicated table tablets, full inventory or cloud payments now.
 
## Required automated/manual acceptance cases
T01 Menu/table: QR for table A cannot access B; stale/static QR alone cannot submit; invalid code throttled; closed session denies new orders. Rapid table reuse does not leak prior visit.
T02 Order: two waiter IDs in same table visit; add after initial order; simultaneous edit version conflict; repeated submit returns one ticket. Price snapshot stays stable after menu price edit; sold-out rejected.
T03 Kitchen: 10 simultaneous tickets display, accepted/ready/rejected/returned timestamps and actors preserved; timings correct; return needs reason, manager adjustment separate.
T04 Network: turn off WAN, lobby/kitchen remain live on LAN; 20 staff orders and state changes with no duplicates; cloud displays last sync; reconnect and compare totals/event counts. LAN down shows disconnected, no false success; reboot hub, recover committed state and outbox. Cloud customer orders never appear accepted without hub ACK; stale pending expires. Provisional target LAN update p95 under 2 seconds on reference devices.
T05 Payment: verified fixtures for each provider: incoming, outgoing, failed, duplicates, decimal/commas, balance numbers, multipart, unknown, no reference. Unknown never counted. Replay 100 duplicate messages yields one payment. Manual cash and manual digital later matched to SMS exactly once. 700 bill and 730 receipt: confirm 30 tip only if intended; identical 700 bills require choice. Split 300+400, prepay + add item, refund/reversal, unpaid reporting. Payment allocations and tips never exceed receipt.
T06 Physical Android: real SIM and controlled actual SMS; test app background/locked/reboot/permissions disabled with manufacturer battery settings; show readiness state and document limits. No raw SMS in cloud or logs.
T07 Cash/tips: correct opening+receipts-expenses-refunds-payouts; digital doesn't affect drawer. Partial tip payout and duplicate prevention; waiter attribution changes audited. Role denies unauthorized discount/refund.
T08 Supplies: buy 10 kg potato, receive 9 kg, discrepancy 1 kg; 5 L oil; link expense without double count; period totals by unit/item; rejected/returned goods retained. No claimed stock balance.
T09 Owner: cloud and local reports agree after sync; unpaid and received separated; date cutoff, ETB, optional tax config checked; CSV/PDF totals agree. Internal bills clearly not fiscal invoices.
T10 Security: cross-tenant requests rejected on hub/cloud, revoked device blocked, expired guest token, rate-limit, no sensitive logs, backups encrypted, restore exact totals. Merchant settings reauth and audit.
T11 UX: customer scan -> menu -> order in reasonable steps, Amharic text no clipping, usable phone and tablet landscape/portrait, kitchen timer legible from working distance.
T12 Subscription: expired customer keeps access to records and export; offline grace clear; no destructive lockout.
T13 Pilot: real busy service with cash/digital/returns, at least 2 restaurants, documented owner feedback and operational failure handling. Measure order-to-kitchen time, missed tickets, reconciliation discrepancies, staff adoption, supply completeness. Fix critical issues before paid launch.

Every task report: ID, scope, files, commands, test counts/results, screenshots where UI, physical-device evidence, failures/limitations, migration/rollback notes, next task. No claims based solely on generated code.
