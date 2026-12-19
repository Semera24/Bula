# Bula Phase 0 — Wireframes and navigation (low fidelity)

Purpose: agree screen content and flow before visual design. Visual identity
(colours, logo, font pairing) is chosen with the owner in BULA-103. Ethiopic font:
Noto Sans Ethiopic (OFL) bundled; every label exists in Amharic and English.

## Navigation map

```
Staff app (one APK, mode chosen at pairing)
 ├─ HUB/LOBBY:  PIN pad → [Tables] [New order] [Cashier*] [Supplies] [Reports*] [More]
 │               * by role. Status bar: Wi-Fi • Kitchen ● • Payment phone ● • Cloud synced 10:42
 ├─ KITCHEN:    Tickets (live) | History | Supplies received     (no money anywhere)
 └─ PAYMENT PHONE: Readiness checklist | Received today | Queue to hub

Customer web:  Menu → Item → Cart → Enter code → Sending… → Status → Pay
Owner web:     Overview | Orders & Sales | Payments | Cash & Shifts | Staff & Tips |
               Menu & Tables | Purchases & Supplies | Expenses | Reports | Settings
Provider web:  Tenants | Devices | Subscriptions | Support access log
```

## 1. Lobby — PIN switch (tablet landscape)
```
┌──────────────────────────────────────────────────────────────────────┐
│ Bula · Café Sheba        ● Kitchen  ● Pay phone  ☁ synced 10:42      │
│                                                                      │
│            Who is working?            ┌───┬───┬───┐                  │
│   [Abebe] [Hana] [Selam] [Manager]    │ 1 │ 2 │ 3 │                  │
│                                       ├───┼───┼───┤   PIN  ● ● ○ ○   │
│                                       │ 4 │ 5 │ 6 │                  │
│                                       ├───┼───┼───┤                  │
│                                       │ 7 │ 8 │ 9 │                  │
│                                       └───┴─0─┴─⌫─┘                  │
└──────────────────────────────────────────────────────────────────────┘
```

## 2. Lobby — Table grid
```
┌ Tables ─────────────── Abebe (waiter) ⏻ ─┬───────────────────────────┐
│ Inside   Terrace   Takeaway               │ T4 · Abebe · 00:37        │
│ ┌────┐ ┌────┐ ┌────┐ ┌────┐ ┌────┐        │ Code: K7Q3M  (for QR)     │
│ │ T1 │ │ T2 │ │ T3 │ │ T4 │ │ T5 │        │ 2 orders · 5 items        │
│ │free│ │ 🍽 │ │BILL│ │ 🍽 │ │PAID│        │  Shiro ×2   ready ✓       │
│ └────┘ └────┘ └────┘ └────┘ └────┘        │  Tibs ×1    preparing     │
│ free = grey · eating = blue ·             │  Macchiato  served        │
│ bill asked = amber · paid = green         │ Total   780.00            │
│ (colour + text label, never colour only)  │ [+ Add order] [Bill]      │
└───────────────────────────────────────────┴───────────────────────────┘
```
Waiter sees totals of own tables only as item list; money columns appear for cashier.

## 3. Lobby — Order entry (POS)
```
┌ T4 · add order ──────────────────────────┬ Cart ─────────────────────┐
│ [Search…]                                 │ Shiro         ×2  [–][+]  │
│ Coffee  Breakfast  Lunch  Juice  Cakes    │   note: less spicy        │
│ ┌──────┐ ┌──────┐ ┌──────┐ ┌──────┐       │ Tibs          ×1  [–][+]  │
│ │photo │ │photo │ │photo │ │SOLD  │       │                           │
│ │Shiro │ │Tibs  │ │Firfir│ │ OUT  │       │ 3 items        510.00     │
│ │180.00│ │150.00│ │120.00│ │      │       │ [ Send to kitchen ]       │
│ └──────┘ └──────┘ └──────┘ └──────┘       │ after send: "Kitchen got  │
│                                           │  it ✓ 10:44" or "Waiting…"│
└───────────────────────────────────────────┴───────────────────────────┘
```

## 4. Kitchen display (landscape, large type)
```
┌ KITCHEN ───────────── 6 open · oldest 14 min ── ● LAN ok 10:45:12 ────┐
│ ┌ T3 · #0041 · Hana ─ 14:02 ┐ ┌ T4 · #0042 · Abebe ─ 06:10 ┐ ┌ Take… │
│ │ 2 × Shiro   [PREPARING]   │ │ 1 × Tibs     [ NEW ]       │ │       │
│ │   "less spicy"            │ │ 2 × Firfir   [ NEW ]       │ │       │
│ │ 1 × Tibs    [READY ✓]     │ │                            │ │       │
│ │ [Accept][Preparing][Ready]│ │ [Accept all]               │ │       │
│ │ [Reject…][Returned…]      │ │                            │ │       │
│ └───────────────────────────┘ └────────────────────────────┘ └───────┘
│ Tickets  |  History  |  Supplies received                             │
└───────────────────────────────────────────────────────────────────────┘
Disconnected: full-width red bar "NOT CONNECTED to lobby since 10:46 —
use paper tickets" ; no new tickets shown as received.
Reject/Return opens reason list: out of stock / wrong order / quality / customer
changed mind / other (text).
```

## 5. Cashier — Payment inbox and match
```
┌ Payments ── Bills waiting (3) ── Inbox (2) ── Unmatched (1) ───────────┐
│ INBOX                         │ MATCH  Telebirr 730.00  10:47           │
│ ● Telebirr 730.00  10:47 SMS  │ from A*** B*** (2519****12)  ref CKM4…  │
│ ● CBE      400.00  10:49 SMS  │ Suggested bills:                        │
│                               │ ○ T3  outstanding 700.00  bill 10:40    │
│ BILLS WAITING                 │ ○ T7  outstanding 700.00  bill 10:44    │
│ T3 700.00 · T7 700.00 ·       │ ⚠ Two bills with the same amount —      │
│ T9 1,240.00 (300 paid)        │   choose one. Nothing is selected.      │
│                               │ Extra 30.00: ( ) Tip for Hana           │
│                               │   ( ) Give change  ( ) Leave unallocated│
│                               │ [Confirm]   [Not ours / dismiss…]       │
└───────────────────────────────┴─────────────────────────────────────────┘
```

## 6. Customer web — menu (360 px)
```
┌──────────────────────┐   ┌──────────────────────┐   ┌──────────────────────┐
│ Café Sheba · T4  አማ│EN│   │ Your order           │   │ Pay 700.00 birr      │
│ [Coffee][Food][Juice]│   │ Shiro ×2     360.00  │   │ ( ) Cash to waiter   │
│ ┌──────────────────┐ │   │ Juice ×1      90.00  │   │ (•) Telebirr         │
│ │ [photo]          │ │   │ Note: [_________]    │   │  Café Sheba          │
│ │ Shiro     180.00 │ │   │ Enter table code     │   │  09•• ••• 123 [Copy] │
│ │ [ Add ]          │ │   │ from your waiter:    │   │  Amount 700 [Copy]   │
│ └──────────────────┘ │   │ [ K 7 Q 3 M ]        │   │ Tip: [None][20][50][_]│
│ …                    │   │ [ Send order ]       │   │ [ I have paid ]      │
│ [ Cart · 2 · 450.00 ]│   │                      │   │ Status: waiting for  │
└──────────────────────┘   └──────────────────────┘   │ cashier to confirm   │
                                                      └──────────────────────┘
Offline: "The restaurant is offline right now. Please order with your waiter."
```

## 7. Supplies received (kitchen)
```
┌ Supplies received ─ Purchase P-0007 · Merkato veg · 19 Dec ───────────┐
│ Item      Bought      Received       Rejected   Note                  │
│ Potato    10.000 kg   [ 9.000] kg    [0.000]    [1 kg short______]    │
│ Oil        5.000 L    [ 5.000] L     [0.000]                          │
│ [ Save receipt ]   (no prices shown to kitchen)                        │
└───────────────────────────────────────────────────────────────────────┘
```

## 8. Owner web — Overview (desktop)
```
┌ Bula ┬─ Overview ── [Today ▾] 19 Dec 2026 ── Last sync 10:42 (2 pending) ┐
│ Over │ Sales (recognised)  Received   Outstanding  Expenses  Tips payable│
│ Order│  12,480.00         11,780.00    700.00     3,150.00    260.00    │
│ Pay  │ Cash count variance: −20.00 (note) · Kitchen median prep 11 min   │
│ Cash │ ┌ Sales by hour ───────────┐ ┌ By method ─────┐ ┌ Top items ───┐ │
│ Staff│ │ ▁▂▅▇▆▃▂▅▆▄               │ │ Cash 52%       │ │ Shiro 41     │ │
│ Menu │ └──────────────────────────┘ │ Telebirr 31% … │ │ Macchiato 37 │ │
│ Purch│ Alerts: 1 unmatched SMS · merchant account changed yesterday      │
│ Exp  │ "Cash received minus recorded outflows is cash flow, not profit." │
│ Rep  │                                                                   │
└──────┴───────────────────────────────────────────────────────────────────┘
```

Test widths: customer 360×740; tablet 800×1280 portrait and 1280×800
landscape; owner web 1366×768 and 1920×1080.
