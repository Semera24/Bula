# Data model and accounting rules

Logical entities (Claude must generate ERD and migration plan):
- tenant/business, branch, business_settings, subscriptions, devices, users, roles, assignments, audit_events.
- sections, tables, table_sessions (state, primary_waiter_id, token hash/expiry, opened/closed time), guest_sessions.
- categories, menu_items, price revisions, availability, media.
- orders (session, actor, submitted/accepted timestamps, revision); order_items (snapshot name, unit_price, quantity, modifiers, notes), kitchen_item_events (status, timestamp, actor, reason).
- bills, bill_lines, adjustments, fiscal_reference; payments (method, provider, amount, source, reference, state), payment_allocations (payment_id, bill_id, amount), payment_events, unmatched/reconciliation_actions; refunds.
- tips (payment allocation/settlement references, amount, attributed staff), tip_settlements and settlement_lines.
- shifts, cash_movements, cash_counts, reconciliation_reports.
- suppliers, supply_purchases, supply_purchase_lines, supply_receipts, supply_receipt_lines, expense_records, categories, attachments (optional), waste/return records.
- outbox_events, command_results/idempotency_keys, sync_checkpoints, backups.

Use UUIDs, tenant/branch in all scoped records, foreign keys, unique provider transaction keys with account/provider context, immutable snapshots, revision numbers, audit actor/device and time. Amounts integer santim; quantities fixed precision and units (kg, g, L, ml, piece). UTC timestamps with Africa/Addis_Ababa display; configurable local day cutoff. Label calendar explicitly; optional Ethiopian calendar display later.

## State and invariants
Table visit: open -> payment pending -> settled/closed; reopening is audited. Payment before eating does not close visit until service complete and staff closes it. Multiple order batches, each item independent. Ticket rejection/return requires reason; manager approves adjustment/refund. Payment: received/unmatched -> allocated (partial/full) or refunded/reversed; manual and SMS events link to one economic payment. No deletion of completed financial events. Bill total = sum price snapshots x qty - approved discounts + configured applicable charges/tax; tax rounding policy documented and tested. Outstanding = finalized bill total minus valid allocations, not tips. Refund activity is linked and auditable; do not count gross collections as net revenue. Cash and digital payments are distinct.
Tip amount never added to sales; tip payable balance = accrued attributed tips - authorized paid settlements/reversals. A customer's extra amount is not inherently a tip. No silent overwrite.

## Bookkeeping and reports
Show gross sales, discounts/returns, net sales; distinguish recognized sales versus collected cash/digital vs outstanding. Net cash movement = recorded inflow minus outflow (with float movements shown separately). Expenses and supply purchases tracked separately, avoid double counting: link a supply purchase to expense/payment record instead of adding duplicate cost. Record quantity ordered, actually received, unit cost, discrepancy and vendor reference. No profit claims unless accounting basis and actual inventory/cost of goods are reliable. Provide cash revenue minus recorded outflows as cashflow, not profit.
Cash expected = opening float + cash collections + other cash-ins - cash refunds - cash expenses/payouts - other cash-outs. Actual counted, variance, approval reason. Digital payments and tips paid digitally must not affect physical cash drawer.
Export owner/accountant reports by date with totals and line detail and adjustment/refund trail; preserve original records, internal receipt references and external authorized fiscal reference. Mark internal document not a tax invoice. Confirm tax rules with accountant/authority before launch; no automated tax filing or statutory compliance claims.
