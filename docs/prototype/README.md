# BULA-103 — interactive UI prototype

A clickable Flutter prototype of Bula with demo data. It is **not** production
code: there is no hub connection, nothing is saved, and every number is
invented. It runs on Android phones and tablets and in a web browser, in
English and Amharic.

Code: `apps/prototype/`. Screenshots: `docs/prototype/screenshots/`.

## Screens

| # | Screen | Route | Who uses it |
|---|---|---|---|
| 00 | Welcome: staff sign in, register a café, invite code | `/` | Everyone |
| 00a | Demo tour (all screens; demo builds only) | `/demo` | — |
| 00b | Register your café (owner sign-up) | `/register` | New owner |
| 00c | Join with an invite code, choose your PIN | `/join` | New staff |
| 00d | About (version, Guangut Software, contact) | `/about` | Everyone |
| 01 | Restaurant setup (4 steps) | `/onboarding` | Owner, first run |
| 02 | Staff login, 4-digit PIN | `/login` | All staff |
| 03 | Waiter tables (areas, my tables, table sheet) | `/waiter` | Waiter |
| 04 | POS ordering (categories, search, cart, send) | `/pos` | Waiter / cashier |
| 05 | Kitchen display (New → Preparing → Ready → Served) | `/kitchen` | Kitchen |
| 06 | Cashier bills, payment and SMS-match reconciliation | `/cashier` | Cashier |
| 07 | Waiter tips (add, cash/digital split, pay out) | `/tips` | Cashier / owner |
| 08 | Supplies stock and expenses | `/supplies` | Kitchen / owner |
| 09 | Owner dashboard | `/owner` | Owner |
| 10 | Guest QR menu and ordering (web) | `/menu?table=t7` | Guest's phone |
| 11 | Owner web administration | `/admin` | Owner, laptop |

## Navigation (phone and tablet)

Every staff screen sits in one frame (`lib/widgets/staff_shell.dart`):

- **Phone** (narrower than 600 dp): the role's main screens in a bottom bar,
  plus **More**. More (or ☰ in the header) opens a menu with the role's
  other screens, language, About, demo tour, switch user and sign out.
- **Tablet**: a blue sidebar with all of that. The ☰ toggle at its top
  collapses it to icons; the choice is kept while you work.

| Role | Bottom bar | In the menu |
|---|---|---|
| Waiter | Tables · New order · Tips | — |
| Cashier | Payments · Tables · Tips | — |
| Kitchen | Kitchen · Supplies | — |
| Owner | Dashboard · Tables · Payments · Kitchen | New order, Tips, Supplies, Back office, Café setup, Guest menu |

The menus only list screens the role may open. The back office (web
layout) and the guest menu open on top, so Back returns to the app.

## Alerts (ring tones)

| Event | Who hears it | Tone | Stops when |
|---|---|---|---|
| Order sent (waiter or guest QR) | Kitchen | "ding-dong", twice | the kitchen starts it |
| Food ready | That order's waiter | rising triple chime | it is served |
| Kitchen problem | That order's waiter | rising triple chime | OK |
| Bill requested | Cashier | two-note bell | the table is paid |
| Bill closed (paid) | That table's waiter | two-note bell | OK |
| Tip recorded | That waiter only | rising triple chime | OK |

After the tone the phone **says** what happened, in the staff member's
language: "New order, table 5", "Food is ready, table 5", "Bill requested,
table 5", "Table 5 is paid. The receipt is done.", "You got a tip, 50 birr".
It uses the phone's own text-to-speech voice (offline, no recordings). A
phone without an Amharic voice says the English sentence. Sound goes to
headphones when they are plugged in. The menu has a separate "Spoken alerts"
switch (D-33).

A banner shows the newest alert; **OK** answers it and tapping it opens the screen. Unanswered alerts ring again every 20 s, 4 times at most. Owners hear an alert while on that role's screen. The menu has an "Alert sounds" on/off switch for the device. Prototype: all roles share one device's memory, so to hear the kitchen ring, send an order as a waiter, then switch user to the kitchen.

## My day

"My day" (footer for waiter and kitchen, menu for the owner) lists today's
orders since midnight, so it starts empty every day:

- Waiter: own orders with amounts; totals for orders, served, paid, sales
  and tips.
- Kitchen: every ticket, no prices; totals for tickets, done, in the
  kitchen, dishes made and average preparation time.
- Owner: the whole café, with the waiter's name on each row.

Sort by newest, oldest, table, amount (not for the kitchen) or status. The
waiter's tables screen also has a sort button: table number, status (most
urgent first) or waiting longest.

## Orders and bills (Phase 2, D-34)

- Kitchen: **Refuse order** on new and preparing tickets, with a reason. The
  order leaves the bill and its waiter hears "refused".
- Cashier bill: a remove button on each line (choose how many and why), a
  **Discount** button (5 %, 10 %, round down), **Receipt**, and
  **All / Half / Amount** before **Take payment**. After a part payment the
  bill shows paid so far and the balance, and stays open.
- Removals and discounts asked by the cashier wait for the owner ("Waiting
  for approval"). The owner hears "Approval needed" and approves or declines
  on the dashboard. The owner's own removal or discount applies at once.
- The receipt is internal and always says it is not a fiscal receipt.

## Sign in and sign up

- Staff sign in on a shared device by picking their name and entering their
  own 4-digit PIN. Five wrong PINs lock that person for 30 s.
- **Staff never sign up on their own.** The owner (or a manager allowed to
  manage staff) adds them and gives each a one-time invite code. On
  `/join` the new staff member enters the code and chooses a PIN that
  nobody else sees.
- **Owners register the café** on `/register`: name, mobile number, optional
  email (for the web dashboard later), café name, city, a PIN, and the
  terms. Then café setup follows.
- Prototype: the forms check their input (Ethiopian mobile number, 6-character
  code without 0/O/1/I/L, PINs that are not easy to guess, matching PINs)
  but send and save nothing. In the real app, an SMS code confirms the
  number and the cloud API creates the account (BULA-403). Staff PIN
  checks stay on the hub (BULA-105).

Add `lang=am` to any route to open it in Amharic, e.g. `/kitchen?lang=am`.
The language button in every header switches live.

## Working demo flows

- Pick a table → POS → add dishes → **Send to kitchen**. The order appears in
  the kitchen display and the table turns "Ordered".
- Kitchen: **Start → Ready → Served** moves the card between columns. The
  waiter's table changes to "Food ready".
- Cashier: open a bill → choose telebirr / CBE Birr / CBE transfer / M-PESA /
  cash. A digital payment is shown being matched to a synthetic
  `DEMO-…` reference. The table is freed and the payment appears in
  Reconciliation.
- Guest QR menu: add dishes → **Place order** → it arrives in the kitchen
  marked "Guest QR". **Call waiter** shows a confirmation.
- Tips: add a cash or digital tip, then pay out. Supplies: receive stock and
  add an expense. Both update the owner dashboard.

## How it is built

- `lib/domain/` holds the plain models and the `RestaurantRepository`
  interface. Screens use only this interface.
- `lib/demo/` holds the demo data and `DemoRestaurantStore`, which is in
  memory only. It is created in exactly one place (`lib/main.dart`), so the
  real hub client can replace it later without changing the screens.
- Money is integer santim everywhere and is formatted by `formatBirr`. Prices
  include 15% VAT, plus a 10% service charge.
- Layouts are responsive: phone (< 600 dp), tablet (≥ 600), wide/web (≥ 900:
  side cart in POS, kitchen columns, admin side bar).

## Run it

Android emulator or device (APK built locally, profile mode):

```
cd apps/prototype
flutter build apk --profile --target-platform android-x64   # emulator
adb -s emulator-5554 install -r build/app/outputs/flutter-apk/app-profile.apk
adb -s emulator-5554 shell am start -n et.bula.bula_prototype/.MainActivity --es route /kitchen
```

Web preview (this PC only, bound to 127.0.0.1, nothing exposed to the network):

```
cd apps/prototype
flutter build web --release
python -m http.server 8090 --bind 127.0.0.1 --directory build/web
```

Then open:

- http://127.0.0.1:8090/ (all screens)
- http://127.0.0.1:8090/#/menu?table=t7 (guest QR menu)
- http://127.0.0.1:8090/#/admin (owner web admin)

Tests: `flutter analyze` (clean) and `flutter test` (5 tests: every route
renders at 390×844 and 1280×800 in English and Amharic without layout errors,
plus the POS → kitchen flow).

## Known limits (honest list)

- **Food pictures are painted placeholders** (`lib/widgets/food_art.dart`) by owner decision D-20,
  not photos. Realistic photos need images we have the rights to use, and
  downloading them needs the owner's approval of source and size.
- **Amharic text is a first draft** by the developer. It needs review by a
  native speaker before any customer sees it.
- No data persists. Restarting the app resets the demo.
- Phase 2 gaps: no screen yet for entering paper orders after an outage
  (the engine supports it), for a waiter asking for a removal, or for giving
  a manager approval rights.
- The web build uses the browser's own fonts. Material chips measured their
  labels too narrow there, so the prototype uses its own `BulaChip`. A
  production web build should bundle its fonts (Latin and Ethiopic), so it
  also works on the restaurant Wi-Fi without internet.
- The admin QR preview is a decorative pattern. It does not scan.
- Screenshots are from the API 34 emulator (1080×2400 phone; tablet = the same
  emulator at 2560×1600, 320 dpi). They were not taken on the A36.
