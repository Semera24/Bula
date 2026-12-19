# Bula Phase 0 — Data model (ERD, constraints, migration plan)

Status: PROPOSAL. The same logical schema exists twice:
- **Hub SQLite** (authoritative for one branch; written only by hub_core).
- **Cloud PostgreSQL** (projection of all tenants + cloud-only tables such as
  subscriptions, guest requests, platform users).

Common columns on every scoped table (not repeated below):
`id uuid PK (v7)`, `tenant_id uuid NOT NULL`, `branch_id uuid NOT NULL`,
`created_at`, `created_by_user_id`, `created_by_device_id`, `revision int NOT NULL DEFAULT 1`.
Financial rows are **append-only**: no UPDATE of amounts, no DELETE. Corrections
are new rows (`reversal_of_id`). Enforced in hub_core and by PostgreSQL triggers.

Money = `bigint` santim (`*_santim`). Quantity = `bigint` milli-units (`qty_milli`) + `unit`.

## 1. ERD (core relationships)

```mermaid
erDiagram
  TENANT ||--o{ BRANCH : has
  BRANCH ||--o{ DEVICE : enrolls
  TENANT ||--o{ USER : employs
  USER ||--o{ ROLE_ASSIGNMENT : has
  BRANCH ||--o{ DINING_TABLE : has
  DINING_TABLE ||--o{ TABLE_SESSION : visits
  TABLE_SESSION ||--o{ GUEST_SESSION : "guest tokens"
  TABLE_SESSION ||--o{ ORDER : contains
  ORDER ||--o{ ORDER_LINE : has
  ORDER_LINE ||--o{ KITCHEN_ITEM_EVENT : status
  MENU_ITEM ||--o{ MENU_PRICE_REVISION : priced
  MENU_ITEM ||--o{ ORDER_LINE : "snapshot of"
  TABLE_SESSION ||--|| BILL : "one bill"
  BILL ||--o{ BILL_ADJUSTMENT : adjusts
  PAYMENT ||--o{ PAYMENT_ALLOCATION : splits
  BILL ||--o{ PAYMENT_ALLOCATION : receives
  PAYMENT ||--o{ PAYMENT_EVIDENCE : "manual / SMS"
  PAYMENT ||--o{ TIP_ACCRUAL : "tip part"
  USER ||--o{ TIP_ACCRUAL : earns
  TIP_SETTLEMENT ||--o{ TIP_SETTLEMENT_LINE : pays
  TIP_ACCRUAL ||--o{ TIP_SETTLEMENT_LINE : settled_by
  SHIFT ||--o{ CASH_MOVEMENT : records
  SHIFT ||--o{ CASH_COUNT : closes
  SUPPLIER ||--o{ SUPPLY_PURCHASE : sells
  SUPPLY_PURCHASE ||--o{ SUPPLY_PURCHASE_LINE : lines
  SUPPLY_PURCHASE_LINE ||--o{ SUPPLY_RECEIPT_LINE : received_as
  SUPPLY_PURCHASE ||--o| EXPENSE : "is the expense"
  EXPENSE ||--o{ CASH_MOVEMENT : "paid from drawer"
```

## 2. Tables

### Tenancy, people, devices
| Table | Key columns | Constraints |
|---|---|---|
| tenants | name, slug, default_language, status | slug UNIQUE |
| branches | tenant_id, name, timezone, day_cutoff_minutes, hub_id, writer_generation | V1: one per tenant (CHECK in app) |
| business_settings | branch_id, tax_mode(none/vat_inclusive/vat_exclusive), tax_bp (basis points), service_charge_bp, rounding_rule, guest_ordering_enabled, receipt_footer | one row per branch |
| users | tenant_id, display_name, phone, pin_hash, pin_algo, web_password_hash NULL, mfa_secret_enc NULL, status | phone UNIQUE per tenant |
| role_assignments | user_id, role(owner/manager/waiter/cashier/kitchen) | UNIQUE(user_id, role) |
| devices | branch_id, role(hub/pos/kitchen/payment_phone), public_key, name, model, app_version, paired_at, revoked_at, last_seen_at | public_key UNIQUE |
| audit_events | actor_user_id, device_id, action, entity_type, entity_id, before_json, after_json, reason, at | append-only |

### Tables, visits, guests
| Table | Key columns | Constraints |
|---|---|---|
| sections | name, sort | |
| dining_tables | section_id, label, public_id (random, for QR), active | public_id UNIQUE; UNIQUE(branch_id,label) |
| table_sessions | table_id NULL (takeaway), kind(dine_in/takeaway), state(open/payment_pending/settled/closed/void), primary_waiter_id, code_hash, code_expires_at, opened_at, closed_at, closed_by, reopened_count | **partial UNIQUE(table_id) WHERE state IN (open,payment_pending,settled)** — one live visit per table |
| guest_sessions (cloud) | table_session_id, token_hash, expires_at, ip_hash, attempts | |
| guest_order_requests (cloud) | table_session_id, guest_session_id, cart_json, state(pending/accepted/rejected/needs_confirmation/expired), expires_at, hub_result | expires_at ≤ created+3 min |

### Menu
| Table | Key columns | Constraints |
|---|---|---|
| menu_categories | name_am, name_en, sort, active | |
| menu_items | category_id, name_am, name_en, description_*, photo_media_id, video_url, available, active | |
| menu_price_revisions | menu_item_id, price_santim, valid_from, set_by | price_santim > 0; current = latest valid_from |
| media | kind, path, bytes, sha256 | |

### Orders and kitchen
| Table | Key columns | Constraints |
|---|---|---|
| orders | table_session_id, source(staff/guest), entered_by_user_id, guest_request_id NULL, ticket_no, submitted_at, kitchen_received_at | UNIQUE(branch_id, business_day, ticket_no); guest_request_id UNIQUE |
| order_lines | order_id, menu_item_id, name_snapshot_am/en, unit_price_santim (snapshot), qty (int ≥1), note, entered_by_user_id, current_status | qty > 0; unit_price_santim ≥ 0 |
| kitchen_item_events | order_line_id, status(received/accepted/preparing/ready/served/rejected/returned/cancelled), reason_code, reason_text, actor_user_id, device_id, at | reason required for rejected/returned (CHECK) |

Timing reports: queue delay = accepted − received; prep time = ready − accepted.

### Bills and payments
| Table | Key columns | Constraints |
|---|---|---|
| bills | table_session_id, bill_no, state(open/finalized/void) | UNIQUE(table_session_id); UNIQUE(branch_id, bill_no) |
| bill_adjustments | bill_id, kind(discount/return_credit/comp/charge), amount_santim (signed), order_line_id NULL, reason, requested_by, approved_by, approved_at | approved_by ≠ NULL to count |
| payment_providers (catalogue) | code, display_name, type(bank/wallet/mfi/cash), modes(manual/sms_verified/link_verified/api_verified), icon_media_id, enabled, sort | code UNIQUE |
| merchant_accounts | provider_code, account_label, account_number_masked, holder_name, active, changed_by, approved_by | changes need owner re-auth + audit |
| payments | method(cash/digital), provider_code, merchant_account_id, amount_santim, state(awaiting_verification/received/reversed/refunded), received_at, recorded_by, txn_ref NULL, dedupe_key NULL | amount_santim > 0; **UNIQUE(branch_id, dedupe_key)** where dedupe_key = provider:merchant_account:txn_ref |
| payment_evidence | payment_id, kind(manual_entry/sms/statement), parser_rule_id, parser_version, sender, sms_received_at, payer_name, payer_phone_masked, device_id | no SMS body, no balance (by design: no column exists) |
| payment_allocations | payment_id, bill_id, amount_santim, allocated_by, reversal_of_id | amount > 0 for normal; Σ per payment ≤ payment.amount (hub_core check in same txn) |
| payment_extra_actions | payment_id, kind(tip/change_returned/refund/left_unallocated), amount_santim, waiter_user_id NULL, consent_by, at | Σ allocations + Σ extras ≤ payment.amount |
| unmatched_sms_events | provider_code, amount_santim, txn_ref, state(new/linked/dismissed), linked_payment_id, dismissed_reason | |
| refunds | payment_id, amount_santim, method, reason, approved_by | ≤ refundable remainder |

Derived (views, never stored): `bill_total = Σ(qty×unit_price) + Σ approved adjustments + charges/tax`,
`bill_paid = Σ active allocations`, `bill_outstanding = total − paid`, `payment_unallocated`.

### Tips
| Table | Key columns | Constraints |
|---|---|---|
| tip_accruals | payment_extra_action_id, waiter_user_id, amount_santim, reversal_of_id | amount ≠ 0 |
| tip_attribution_changes | tip_accrual_id, from_user, to_user, amount_santim, reason, approved_by | creates reversal + new accrual |
| tip_settlements | waiter_user_id, total_santim, method(cash_drawer/cash_owner/transfer), external_ref, paid_by, staff_ack_at | total ≤ payable at time of commit |
| tip_settlement_lines | tip_settlement_id, tip_accrual_id, amount_santim | Σ per accrual ≤ accrual amount (no double settlement) |

### Cash
| Table | Key columns | Constraints |
|---|---|---|
| shifts | cashier_user_id, opened_at, opening_float_santim, closed_at, state | one open shift per branch (partial UNIQUE) |
| cash_movements | shift_id, kind(float_in/sale_cash/other_in/refund_out/expense_out/tip_payout/other_out/bank_deposit), amount_santim (>0), direction, ref_type, ref_id, reason | |
| cash_counts | shift_id, counted_santim, expected_santim (snapshot), variance_santim, counted_by, note, approved_by | variance ≠ 0 needs note |

### Supplies and expenses
| Table | Key columns | Constraints |
|---|---|---|
| suppliers | name, phone, tin NULL | |
| supply_items | name_am, name_en, default_unit | |
| supply_purchases | supplier_id, purchased_at, vendor_ref, proof_media_id, payment_method, paid_state(unpaid/paid/partial), expense_id | expense_id UNIQUE (one expense per purchase) |
| supply_purchase_lines | purchase_id, supply_item_id, qty_milli, unit, unit_cost_santim, line_total_santim | line_total = round(qty×unit_cost) documented |
| supply_receipts | purchase_id, received_by (kitchen user), received_at | |
| supply_receipt_lines | receipt_id, purchase_line_id, qty_received_milli, qty_rejected_milli, discrepancy_note | received+rejected ≤ ordered unless note |
| expense_categories | name_am, name_en, is_supply | |
| expenses | category_id, amount_santim, spent_at, payee, payment_method, proof_media_id, approved_by, reversal_of_id, source(manual/supply_purchase) | supply purchases create exactly one expense |
| waste_records | supply_item_id or menu_item_id, qty_milli, unit, reason | |

### Sync and operations
| Table | Key columns | Constraints |
|---|---|---|
| command_results (hub) | command_id PK, device_id, result_json, seq | idempotency |
| events (hub) | seq PK autoincrement, type, entity_id, revision, data_json, committed_at | append-only |
| outbox_events (hub) | seq, writer_generation, acked_at | |
| sync_checkpoints (cloud) | hub_id, writer_generation, last_seq | UNIQUE(hub_id, writer_generation) |
| entitlements | tenant_id, plan, valid_until, grace_until, signed_token | |
| backups | path/remote_key, sha256, created_at, verified_restore_at | |

## 3. Key invariants (tested in BULA-2xx/3xx)
1. Σ allocations + Σ extra actions per payment ≤ payment amount.
2. A tip exists only as an extra action with explicit consent; tip ≤ unallocated.
3. Session cannot close while outstanding > 0 unless an approved `close_exception` audit exists.
4. A dedupe_key appears once per branch; manual digital payment later matched to an
   SMS adds `payment_evidence`, never a second payment.
5. Outstanding never includes tips; sales never include tips.
6. Order-line price is the snapshot; later menu price changes do not change it.
7. Cash expected = opening float + cash ins − cash outs (digital never touches it).
8. One supply purchase → at most one expense.

## 4. Migration plan
- Hub: Drift schema versions with step-by-step migrations and a migration test
  per version (open old DB fixture → migrate → assert). Never destructive.
- Cloud: Laravel migrations, forward-only in production; each migration has a
  tested rollback in dev/staging.
- `shared/contracts` version number bumps with any event shape change; hub and
  cloud accept N and N−1.

---

## 5. Revision 1 — review corrections (19 Dec 2026)

These replace the earlier rows where they conflict.

### 5.1 Merchant payment destination (correction 7)
`merchant_accounts` gains:
| Column | Note |
|---|---|
| destination_kind | phone_wallet / bank_account / till_or_merchant_code |
| destination_value_enc | **full** number/code, encrypted at rest (hub key; cloud KMS-style key) |
| destination_display_masked | for lists, reports, staff screens |
| holder_name | as the provider shows it to payers |
| state | draft → pending_owner_approval → active → retired |
| approved_by, approved_at, owner_reauth_at | owner re-authentication required |
| effective_from | changes visible on all devices with a 24 h banner |
The full destination is decrypted only for: the customer pay screen of an open,
code-verified session; the printed table card the owner chooses to print; the
owner's settings screen. Never in logs, exports for staff, or kitchen data.
Payments keep `merchant_account_id` + a snapshot of the masked destination.

### 5.2 Historical tax and bill revisions (correction 8)
- New `tax_profiles` (append-only): tax_mode, tax_bp, service_charge_bp,
  service_charge_base (items / items_after_discount), tax_on_service_charge
  (bool), rounding_rule (santim / 0.50 / 1 birr, half-up), valid_from.
- `bills` gains `tax_profile_id` (snapshot at bill creation) and `revision`.
- New `bill_revisions`: bill_id, revision, subtotal, discounts, service_charge,
  tax, rounding_adjustment, total (all santim), reason, created_by. Totals are
  computed and **stored** per revision; completed (finalized/settled) bills are
  never recalculated with current settings.
- New `fiscal_references`: bill_id, kind (fiscal_receipt / e_invoice /
  manual_cash_register), external_number, device_or_system_id, issued_at,
  recorded_by; UNIQUE(branch_id, kind, external_number).

### 5.3 Purchases, receipts and supplier payments (correction 9)
Three separate facts:
- **Incurred** — `supply_purchases` (+ lines): what was bought and owed. Creates
  one *accrued* expense record (`expenses.source = supply_purchase`,
  UNIQUE(purchase_id)) used for the "expenses incurred" report.
- **Received** — `supply_receipts` (+ lines): physical quantities, no money.
- **Paid** — new `supplier_payments`: purchase_id (or supplier_id for
  on-account), amount_santim, method, paid_at, cash_movement_id NULL, reference.
  Σ payments per purchase ≤ purchase total (+ approved adjustments); partial
  payments allowed; `paid_state` derived, not stored.
Cash reports count only `supplier_payments` that left the drawer; incurred
expense reports count the purchase once. Manual non-supply expenses also split
into incurred (`expenses`) and paid (`expense_payments`) so nothing is counted
twice.

### 5.4 Kitchen quantities, refunds and actors (correction 10)
- Partial kitchen quantities: `kitchen_item_events` gains `qty` (int ≥ 1,
  ≤ line qty). A line of 3 can be 2 ready + 1 rejected. Invariant: for each line,
  Σ qty by terminal state (served + rejected + returned + cancelled) ≤ line qty;
  the line's display state is derived from these counts.
- Refund / reversal invariants:
  1. Σ refunds + Σ active allocations + Σ active extras (tip/change) per payment
     ≤ payment amount. To refund money already allocated to a bill, reverse that
     allocation first (with approval); the remainder can never go negative.
  2. A reversal row references exactly one original row, same amount with
     opposite sign; an original can be reversed once (UNIQUE(reversal_of_id)).
  3. Reversing an allocation re-opens the bill's outstanding amount; reversing a
     payment first requires reversing its allocations, tips and extras.
  4. A tip already settled to a waiter cannot be reversed without a matching
     negative settlement line (recorded debt to the waiter), approved by owner.
  5. Rejected/returned kitchen items never change money by themselves; only an
     approved `bill_adjustment` does.
- Actor types: `actor_kind` (staff / guest / system / cloud_owner) on orders,
  events and audit rows; guest actors carry `guest_session_id` and are limited as
  in 02 §8.3.

### 5.5 Sync identity (correction 4)
`events`, `outbox_events`, `command_results` and cloud `sync_checkpoints` all
carry `writer_generation`; event primary key `(hub_id, writer_generation, seq)`.
New `hub_generations`: hub_id, generation, started_at, retired_at, retired_by,
reason, backup_id.
