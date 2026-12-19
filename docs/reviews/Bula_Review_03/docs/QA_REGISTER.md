# QA register — review 03
Screenshots only; no code inspection or live interaction. Priority refers to production risk. C = critical, H = high, M = medium. "Not shown" does not mean absent in code.

| ID | Priority | Evidence / observation | Acceptance criteria |
|---|---|---|---|
| QA-001 | C | Launcher exposes modules in demo; waiter Abebe sees T4's amount, assigned to HA. | Production login redirects to allowed views; other tables occupancy only, no unauthorized amounts or changes. Test direct routes, hub API and stream scopes, tenant boundary. |
| QA-002 | C | Backup/recovery not shown. | Verified encrypted snapshots, off-device status, manual export, replacement restore, no duplicate replay. |
| QA-003 | C | phone_en_02_login shows demo PIN 1234; keypad runs below fold. | No shared PIN in release, individual credential, lock/rate limit, switch clears data, keypad fits/scrolls. |
| QA-004 | C | Onboarding hub switch and status text. | Owner authorization, secure pairing/revocation, one writer, controlled replacement, actual status. |
| QA-005 | H | phone_am_03_waiter blank; tablet_en_09_owner Flutter logo. | Reproduce and distinguish transient splash vs failure; branded loading and actionable timeout/retry; no blank destination. |
| QA-006 | H | tablet_en_04_pos shows 10% service and 15% VAT. | Configurable, approved settings, effective rate snapshots; correct totals inclusive/exclusive/rounding; no fiscal claims. |
| QA-007 | H | Cashier screenshots only show unselected/open bills. | Detail shows total/paid/due, cash, manual digital, SMS candidate selection and approval, duplicate prevention, reversals audited. |
| QA-008 | H | Kitchen header 3 orders vs 4 visible (2+1+1); whole-ticket buttons, returns not shown. | Clarify count, partial quantities and timestamps, kitchen ready/waiter served, accepted reasons and history. |
| QA-009 | H | Tips screen shows Add tip and Pay out; cash/digital totals, no payable vs paid. | Own tips visibility; cash direct vs held; authorized approvals, payout history/idempotency. |
| QA-010 | H | Stock bars and receive, expense action; consumption not shown. | Receipts/counts/waste/adjustments, purchase vs payment not double-counted, last count time. |
| QA-011 | H | Owner/admin payment mix 35+15+7+35+6=98%; digital listed 91% vs 92% center; no bar scale. | Recompute from one denominator, documented rounding, meaningful axes, date ranges, sales vs receipts and expenses/unpaid. |
| QA-012 | H | Guest QR page shows table but not session verification. | Optional guest ordering tied to active visit; expired codes denied, old data inaccessible, ack or honest pending, rate limit and offline fallback. |
| QA-013 | M | Food illustrations look almost identical. | Actual optional photo upload, compact text-only mode; distinct labels and accessible actions. |
| QA-014 | M | Truncated names/statuses, some mixed EN/AM; Amharic QR capture resembles English. | Review translation/native typography and long text. Test device widths/large font, language persists, no lost critical status. |
| QA-015 | M | Tall cards/hero on phones; tablet split layout useful. | Compact role landing and POS, sticky cart with safe-area padding, useful empty/loading/error states, readable statuses and no occlusion. |

## Regression evidence checklist
For each issue record commit, device/OS/locale, steps, expected, actual, status, automated/manual test ID, screenshot/log (sanitized), and blocking dependency. Test Android 8/9 client build separately from verified real-device compatibility; test modern Android hub on supported hardware.
