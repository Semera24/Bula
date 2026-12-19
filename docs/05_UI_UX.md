# UI/UX requirements

Design original polished, friendly Bula interface, not a copy of existing commercial POS. Mobile-first customer, landscape/portrait tablet for staff, wide dashboard desktop. Amharic/English with reliable Ethiopic font, accessible contrast, large touch targets, clear error and empty states. Use meaningful photos for food, optimized size; optional video links with bandwidth warning, no autoplay. Create design tokens and prototype before committing feature screens. Choose final visual identity with owner.

## Customer mobile web
Menu header: restaurant name/table, language, category navigation, item image/name/price/availability, detail and optional video, cart count/total. No account required. Session entry code shown only when ordering needed. Cart quantity + notes and submit; order acknowledgement and status; add items / request waiter / request bill; pay screen with chosen method, owner account, copy and verified official link if available, explicit tip including no tip, payment pending vs confirmed. Clear offline fallback; never show inaccurate payment status.

## Lobby/tablet
PIN role switch; home shows live tables with available/occupied/awaiting bill/paid indicator. Table detail primary waiter, order history, running balance and add order. POS category/item grid + current cart, send to kitchen, confirmation. Cashier view pending bills, payment inbox and unmatched queue, match details, manual payment, tip, internal bill and reconciliation. Expense form, daily stock receipt summary, local report, sync indicator and backup status. Owner/manager controls for discounts/returns. Don't expose financial views to waiter.

## Kitchen display
Large ticket cards sorted by age, table, waiter, order number, item notes, timer and actions accepted/preparing/ready/rejected/returned. Per-item states and explicit reason selection. Sound optional on new ticket; accessible color+text state. History tab; supply receipt form with product, unit, quantity, purchase link and discrepancies. TV display optional mirror, not additional paid hardware. Kitchen staff tablet is action device. Disconnect banner and last update time; do not falsely mark new tickets received.

## Owner web
Sidebar: Overview, Orders & Sales, Payments, Cash & Shifts, Staff & Tips, Menu & Tables, Purchases & Kitchen Supplies, Expenses, Reports, Settings. Responsive top KPIs, date range, branch (only one V1), last sync, alerts. Charts for sales by time/method and top products; drilldowns into raw records; exports. Show sales vs received, outstanding, expenses, tip payable, cash discrepancy, supplies and timing; no unsupported profit figure. CRUD + approval/audit views, merchant account changes reauth. Subscription/support separate.

## Provider web admin
Tenant list, onboarding and subscription/expiry, device health, version, support/revocation, authorized scoped access logs. No cross-tenant data leak; not a combined financial dashboard.

Prototype screens: customer menu/cart/pay, table grid, waiter order, kitchen display, payment match, supplies receipt, owner home. Owner approves before broad UI build. Test 360px customer width and realistic tablet portrait/landscape; responsive dashboard. Keep steps short and no redundant labels.
