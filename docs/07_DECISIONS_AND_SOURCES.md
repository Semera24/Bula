# Decisions, unresolved questions and references
Date: 19 Dec 2026. Owner questionnaire is source of product intent. Below are proposed interpretations requiring approval.

## Decisions to validate
- Product name Bula; one branch per tenant in V1, target non-star small/mid businesses; start pilot with a narrow group.
- Shared lobby tablet and kitchen tablet, primary waiter per visit, optional owner/dedicated payment phone.
- QR static menu identifier plus temporary waiter-provided session access code (not merely an open table flag).
- Guest ordering direct to kitchen after hub acceptance; menu browsing public. When WAN unavailable, guest QR ordering may be unavailable; staff LAN ordering remains mandatory. No network means no guaranteed cross-device communication.
- Android hub candidate first; approve dedicated host only if physical spike demonstrates need. Determine device ownership/power/router setup, monthly hosting and support cost. Cloud authoritative read projections; local writer.
- Tips collected by restaurant; explicit intention and audited attribution; basic split payments, no item-level splitting. Confirm staff tip policy and tax/accounting treatment with local advisor.
- Provider catalogue manual first; automatic parsers only validated provider templates. Official app deeplinks/API need provider confirmation. Determine which owner phones/account(s) actually used; do not assume all providers permit payment links.
- Bookkeeping/exports not fiscal invoicing; owner/accountant confirm local tax, retention and compliant receipts before pilot. Record external fiscal reference.
- Basic purchase/receipt/expense rather than recipe inventory; no profit claims without appropriate accounting inputs.
- Monthly subscription; price undecided, manual activation first, offline grace and data access. Validate pricing with restaurants.
- Final brand/logo/domain and licensing terms undecided. No existing code inspected and no hardware feasibility tests performed yet.

## Research sources (checked 19 December 2026)
- National Bank of Ethiopia, financial institution directory: https://nbe.gov.et/financial-institutions/
- NBE banks: https://nbe.gov.et/financial-institutions/banks/
- NBE payment instrument issuers and operators: https://nbe.gov.et/payment-instrument-issuers-system-operators/
- NBE microfinance directory (Amharic): https://nbe.gov.et/am/የፋይናንስ-ተቋማት/አነስተኛ-የፋይናንስ-ተቋማት-ሥራ/
These directories establish institution/provider identity, not merchant API/deeplink availability or popularity.
- Google Play SMS policy: https://support.google.com/googleplay/android-developer/answer/10208820?hl=en — permission exception categories exist; approval required, no guarantee.
- Android SMS intents: https://developer.android.com/reference/android/provider/Telephony.Sms.Intents — validate against current installed target SDK.
- Android foreground-service restrictions: https://developer.android.com/develop/background-work/services/fgs/restrictions-bg-start — avoid unnecessary permanent service.
- Ethiopia Ministry of Revenue Tax Invoices Usage and Administration amendment directive 1099/2025: https://www.mor.gov.et/DomesticDirectives/1769229472244-478414636-pdf-1099.pdf — fiscal invoice requirements must be reviewed with qualified local accountant/authority. Restaurant menu QR or Bula internal receipt is not a statutory tax invoice.
These are planning references, not a certification of legal compliance. Claude must verify latest applicability, permissions and official integration documentation before implementation/release.

## Phase 0 proposals (19 Dec 2026, awaiting approval)
Full list with recommendations: docs/phase0/00_PHASE0_REPORT.md §4 (D-01 … D-14).
- P-01 Hub logic in a pure-Dart package (`hub_core`) so the same code runs on the Android lobby tablet or a PC fallback.
- P-02 Lobby UI calls hub in-process; kitchen and payment phone are thin LAN clients; no automatic failover, writer generation on restore.
- P-03 Pairing by QR with pinned self-signed certificate + one-time code; per-device Ed25519 keys; staff PIN separate (Argon2id).
- P-04 Hub dials out to cloud (push batches + long-poll inbox); guest order requests expire after 3 minutes; cloud refuses guest orders when hub heartbeat > 30 s old.
- P-05 SMS parsed inside the Kotlin receiver with rules shared with the Dart parser; only structured events stored; no raw body anywhere.
- P-06 No automatic payment allocation; cashier confirms every match.
- P-07 One supply purchase creates exactly one expense.
- P-08 Hub time authoritative; business-day cut-off setting (default 04:00).

## Sources added in Phase 0
- Android local network permission (ACCESS_LOCAL_NETWORK enforced for target SDK 37+): https://developer.android.com/privacy/local-network-permission
- Google Play permissions declaration / exceptions: https://support.google.com/googleplay/android-developer/answer/9047303

## Owner decisions (19 Dec 2026, after independent review)
D-01 conditional approve (Android hub first, pure Dart hub_core, Windows/Linux fallback) · D-02 spikes approved · D-03 verbal fallback accepted · D-04 native PHP 8.4 + Composer + PostgreSQL 17, install only when needed with separate approval · D-05 waiters' own authorised phones allowed · D-06 A36 + emulator + another device if available, no purchases · D-07 copy reviewed Weraje Ale code only · D-08 synthetic fixtures only in Git · D-09 no printer integration; PDF bills + outage sheet · D-10 accountant pending · D-11 no hosting purchase yet · D-12 identity in Phase 1, no domain yet · D-13 price at pilot · D-14 configurable cutoff, default 04:00, staff closes visits.
Review corrections 1–14 adopted (see docs/phase0 rev 1 sections). Repository is public: no push of code until the owner confirms visibility.

## BULA-102 proposals (awaiting review)
- P-09 Event-stream clients must resume from last seq; kitchen shows "reconnecting" < 3 s before "disconnected".
- P-10 Hub runs in its own Android process with a watchdog that restarts a stopped service (spike showed a repeated crash leaves it stopped).
- P-11 TLS private key generated in software, stored encrypted by an Android Keystore / Windows DPAPI key (dart:io cannot use non-exportable Keystore keys).
- P-12 Decide Direct Boot vs "unlock tablet after power cut" for hub start-up.
- P-13 Spike measurements use profile/release builds only.

## Sources added
- Android local network permission (hub accepting incoming connections also needs ACCESS_LOCAL_NETWORK at target SDK 37+), per owner's review of https://developer.android.com/privacy/local-network-permission (not re-fetched by Claude in this task).

## 19 Dec 2026 (night)
- Owner: no second Android device available; the two-device private Wi-Fi (WAN off) gate is deferred, not waived. Laptop must stay on library Wi-Fi (the session needs internet), so the phone-hotspot test was not run.
