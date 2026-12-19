# Bula — development starter packet
Version 1.0 | 19 December 2026 | Proposed product baseline for approval

Bula is an independent Ethiopian café/restaurant automation and bookkeeping product. Its first commercial release includes QR ordering, waiter ordering, kitchen display, payment reconciliation, tips, supply receipts, expenses and an owner web dashboard. It is not a fiscal invoicing platform or a payment processor.

## Start here
1. Extract this archive into the empty project root `C:\Users\yonas\TheProject\Bula` (files should be directly in that folder).
2. Open Claude Code in that folder; paste START_WITH_CLAUDE.md.
3. Claude must read every file before starting Phase 0. Review its architecture and test plan before implementation.
4. Do not modify Weraje Ale; inspect it read-only and copy only reviewed, reusable components with proper authorization.

## Documents
- CLAUDE.md — standing engineering instructions.
- docs/01_PRODUCT_REQUIREMENTS.md — customer journeys, scope and roles.
- docs/02_ARCHITECTURE.md — local-first operation, sync, security and deployment.
- docs/03_DATA_AND_FINANCE.md — business schema and accounting rules.
- docs/04_PAYMENTS_AND_TIPS.md — reconciliation, provider catalogue, tip settlement.
- docs/05_UI_UX.md — mobile, kitchen, customer web and admin requirements.
- docs/06_ROADMAP_AND_ACCEPTANCE.md — delivery phases, test gates and pilot.
- docs/07_DECISIONS_AND_SOURCES.md — decisions, open questions, source links.
- docs/PROGRESS.md — development journal template.
- START_WITH_CLAUDE.md — initial prompt.

No application code, machine setup or new dependencies have been installed by this packet. Proposed implementation details are subject to Phase 0 validation.
