# Bula cloud API (W1–W4)

The server the café hubs send their events to, and the owner's web sign-in.
Dart, so it runs hub_core's own schema, money and projection code (D-27,
D-35). Plain `dart:io`; the only new package is the PostgreSQL driver
`postgres` 3.7.2.

W2 adds the public pages (landing, privacy, account deletion), the
subscription pay page with the telebirr receipt check, activation codes and
the operator pages under `/admin`. W3 adds the café owner's dashboard
under `/owner`. W4 packages it: `Dockerfile` here, the rest in `deploy/`,
how to run it on the VPS and the backups in `docs/DEPLOY.md`.

## Endpoints

| Method and path | Who | What |
|---|---|---|
| `GET /health` | anyone | `{"status":"ok"}` when the database answers with the expected schema, else 503 |
| `POST /api/hub/sync` | a café hub, `Authorization: Bearer <hub token>` | body `{"writer_generation": n, "events": [...]}` (at most 1,000 events, 4 MB). Answer `{"status": "accepted" \| "gap" \| "conflict" \| "staleWriter" \| "unknownBranch", "received_seq": n}`. The hub resends from `received_seq + 1`. The body may be gzip (`Content-Encoding: gzip`), at most 4 MB unpacked; an empty `events` list just answers how far the cloud holds (`received_seq`). |
| `POST /api/auth/login` | owner or manager | `{"login", "password"}`. Sets the session cookie |
| `POST /api/auth/logout` | signed in | ends the session |
| `GET /api/me` | signed in | name, role, café, `paid_until` |
| `GET /api/me/report` | owner, or a manager with "view financial reports" | the day report as JSON: `?day=YYYY-MM-DD` (Addis time, default today) and `&branch=<id>` (default the first). Same numbers as the `/owner` pages |
| `POST /api/me/activate` | café owner | `{"code": "BU-…"}`. Adds the code's months to `paid_until` (from today, or from the current end if later). 10 tries per 10 minutes per account; an unknown, used or cancelled code gets one answer |

### Public pages (HTML, no scripts)

English by default, Amharic with `?lang=am` (the Amharic is a draft for a
native speaker to check).

| Path | What |
|---|---|
| `GET /` | landing |
| `GET /privacy` | privacy policy (English in full, Amharic summary) |
| `GET, POST /delete-account` | ask for an account to be deleted (5 per 10 minutes per address) |
| `GET /pay` | the company telebirr number and the plans; 503 until an operator sets the receiver |
| `POST /pay` | paste the telebirr SMS, the receipt link or the transaction number (10 per 10 minutes per address). Only the transaction number is kept. Answers with a redirect to a private status link `/pay/s/<token>` |
| `GET /pay/s/<token>` | waiting, paid (with the activation code), flagged or rejected |

How a payment is checked:

1. The server reads the receipt from `transactioninfo.ethiotelecom.et`
   (certificates checked, 60 s timeout).
2. It must be completed, paid to the receiver set in the operator pages
   (same name, same last 4 digits), for the price of an active plan, and
   not older than `max_age_days` (default 3).
3. If all pass, the payment is verified and the status link shows the code.
   If one fails, it is flagged for an operator. If the receipt cannot be
   read, it waits and is checked again every 5 minutes; after 24 hours it
   is flagged.

The code is derived from the status-link token, so the server stores only
the SHA-256 of each. A transaction number can be used once.

### Owner dashboard (`/owner`, W3)

Server-rendered, English and Amharic (`lang=am`, draft). Signs in with
the same accounts and cookie as `/api/auth/login`, and counts the same
tries.

**Layout** (`lib/src/web_ui.dart`, shared with `/admin`): a full-height blue
sidebar in the Guangut colours with groups and icons, whose list scrolls on
its own; a top bar with the page title and the search box; the account menu
(profile, change password, appearance light / dark / device, language, sign
out). On phones the sidebar slides in from the ☰ button. Every table sorts
by any column (`?sort=&dir=`) and comes in pages of 25 (`?page=`), keeping
the page's other parameters. Dates read `21 Dec 2026, 14:05`, Addis time.

**Script (D-37).** Everything works without JavaScript. `/assets/bula.js`
(one small same-site file, `script-src 'self'`, nothing inline) only adds:
Ctrl+K or `/` to search, show / hide password, a filter box for the rows on
screen, "are you sure?" before deleting or resetting, and copy buttons.

| Page | Shows |
|---|---|
| `/owner` | the day: sales, orders, average order, tips, waiting approvals; today also open tables and orders still in the kitchen; payment mix, most sold items, cancelled orders, approved discounts and voided payments |
| `/owner/payments` | the day's payments: time, table, method, amount, tip, transaction number, who received it, voided and why |
| `/owner/approvals` | discounts and item removals waiting (any day) and the ones decided that day. Read-only: decisions are made on the hub |
| `/owner/staff` | names, roles, active |
| `/owner/menu` | items, category, price, available (read-only: the menu is changed on the hub) |
| `/owner/team` | owner only: who may sign in here, their role, last sign-in; add a person, change a role, reset a password, turn off, delete |
| `/owner/account` | your name and password |
| `/owner/search?q=` | staff, payments (transaction number or amount, any day), orders (number), tables, menu items, team accounts and pages |
| `/owner/subscription` | paid until; the owner enters an activation code here |

Every page shows when the café's hub last sent data. Pick another day
with the date box or the day before / next day links.

**Same numbers as the hub.** The report is `dayReport` in hub_core
(`packages/hub_core/lib/src/report.dart`), a pure function of the
entities' states. The hub runs it on its own entities; the cloud loads
the synced copies (`sync_entity`) the day needs and runs the same function.
`test/owner_test.dart` compares the two for four days of a made-up café.

**Who sees what.** The owner sees everything. A manager sees sales and
payments only if the owner gave them "view financial reports" on the hub;
otherwise staff and menu; search leaves payments and orders out for them.
Only the owner can enter a code or manage the team.

**Accounts (`lib/src/accounts.dart`).** A person added from the team page
gets a temporary password (12 characters, no 0/O/1/I/L), shown once to
whoever made it. At the first sign-in they can open only their account page
until they choose their own password; `/api/me` says so in
`must_change_password`. Resetting a password does the same and signs the
person out everywhere; turning an account off signs it out too. Nobody
changes, turns off or deletes their own account on the team page, so a café
always keeps the owner who manages it. Café accounts are changed only inside
their own café: `web_account` has row-level security for adding, changing
and deleting (migration `cloud_0003_accounts`).

### Operator pages (`/admin`)

Bula staff only. Accounts come from `admin.dart add-operator`; cookie
`bula_op` (path `/admin`, HttpOnly, SameSite=Strict); every form carries a
token tied to the session. Admins can change things; viewers can only look
and see the receiver number masked.

- Payments: flagged, waiting, verified and rejected; approve with a plan,
  reject with a reason the payer sees, check the receipt again.
- Codes: make a code for cash or other payments (shown once), cancel an
  unused one.
- Plans and receiver: the receiver name and number (Bula's own company
  number, not Weraje Ale's), the age limit, the plans and their prices.
- Delete requests: mark done or dismissed. Then the contact is masked and
  the reason removed; closed requests are deleted after 90 days.
- Cafés: each café, its status, paid until, owners, number of accounts and
  last sync.
- Team: operator accounts, the same as the owner's team page (admins
  manage, viewers look). Account: your name and password.
- Search: cafés (name or id), café accounts, subscription payments
  (transaction number), codes (ref, note, café), delete requests and
  operators.

Answers are JSON. Requests with a body must be `Content-Type:
application/json`; this also blocks cross-site form posts.

## Security rules in the code

- **Tenant isolation.** Each request runs as the API role. That role is
  not the tables' owner, is not a superuser and has no BYPASSRLS. Business
  queries run in a transaction that first sets `bula.tenant_id`, so
  PostgreSQL's row-level security shows only that café's rows. With no
  café set, it shows nothing.
- **Hub tokens.** 32 random bytes, shown once by `admin.dart add-hub`.
  Only their SHA-256 is stored. A revoked token is refused.
- **Passwords.**
  - PBKDF2-HMAC-SHA256 with 310,000 rounds and a random salt (about 1.4 s;
    the reason is in `lib/src/passwords.dart`).
  - The check runs on a separate isolate, so other requests are not held
    up.
  - Unknown logins, wrong passwords, and disabled or locked accounts get
    the same message and take the same time.
  - 5 wrong passwords lock the account for 15 minutes. One address gets at
    most 20 sign-in tries per 10 minutes.
- **Sessions.** Cookie `bula_session`: HttpOnly, SameSite=Strict, and
  Secure unless `BULA_SECURE_COOKIES=false` (local tests only). Sessions
  last 12 hours, and only their SHA-256 is stored.
- **Logs** carry method, path, status and time only. Never bodies,
  query strings, tokens (status links show as `/pay/s/…`), passwords,
  amounts or client addresses.
- **Pasted SMS.** Only the transaction number is taken from it. The SMS,
  the payer's name and the balance are never stored or logged.
- **Pages.** Public pages are sent with a Content-Security-Policy that
  allows no scripts; the signed-in pages allow only `/assets/bula.js` from
  this site (D-37), nothing inline, and no connections.
- **Owner forms** (sign-in, sign-out, code, team, account, appearance) need the session's form token
  and are refused when the browser says they come from another site
  (`Origin`). The owner pages use `Referrer-Policy: same-origin`, because
  with `no-referrer` browsers send `Origin: null` for the page's own forms.
- **Client address** for rate limits is the connection's, or with
  `BULA_TRUST_PROXY=true` the last `X-Forwarded-For` entry (only behind
  Caddy).
- **Database TLS.** `BULA_DB_SSL=require` checks the server certificate
  (`verify-full`). Certificate checks are never turned off.

## Settings (environment variables)

| Variable | Default | |
|---|---|---|
| `BULA_HOST`, `BULA_PORT` | 127.0.0.1, 8080 | use `0.0.0.0` inside a container |
| `PGHOST`, `PGPORT`, `PGDATABASE` | 127.0.0.1, 5432, bula | |
| `BULA_API_USER`, `BULA_API_PASSWORD` | required | the role requests run as |
| `PGUSER`, `PGPASSWORD` | none | the tables' owner. Needed only to migrate on start and for `bin/admin.dart` |
| `BULA_DB_SSL` | disable | `require` when the database is on another machine |
| `BULA_SECURE_COOKIES` | true | |
| `BULA_MIGRATE_ON_START` | true | |
| `BULA_TRUST_PROXY` | false | true only behind the reverse proxy |

## Database migrations

At start, as the owner role, the server applies whatever is missing:

1. hub_core's generated cloud schema (`db/postgres/0001`–`0003`, the same
   text as in Git);
2. the cloud-only `cloud_0001_web_auth`, which adds `web_account`,
   `web_session` and `hub_credential`;
3. `cloud_0002_subscriptions` (W2): operator accounts and sessions,
   settings, plans, payments, activation codes, paid-until per café and
   deletion requests;
4. `cloud_0003_accounts`: must-change-password, last sign-in and who added
   the account, on both account tables; row-level security on `web_account`
   for adding, changing and deleting (reading stays open, for sign-in).

Each migration is recorded with its SHA-256. If an applied one later has
different text, the server stops: write a new migration instead of
editing an old one.

A database set up earlier with psql (such as `bula_dev`) is adopted from
its `schema_version`, so nothing is applied twice.

## Run on the laptop

PowerShell, from `apps/cloud`, with the local database settings from the
git-ignored `.env.postgres-dev` loaded into the environment:

```powershell
dart run bin/server.dart
dart run bin/admin.dart create-cafe cafe-a "Café A" main "Main"
$env:BULA_NEW_PASSWORD = '<a password>'; dart run bin/admin.dart add-owner cafe-a owner@example.test "Owner name"
dart run bin/admin.dart add-hub cafe-a main hub-1
$env:BULA_NEW_PASSWORD = '<a password>'; dart run bin/admin.dart add-operator op@example.test "Operator name" admin
```

Then sign in at `/admin`, set the receiver and the plans under "Plans and
receiver", and `/pay` opens. The café owner signs in at `/owner`.

## Build a native binary

`dart compile exe` refuses this app (hub_core depends on sqlite3, which has
a build hook), so:

```powershell
dart build cli -t bin/server.dart -o build/server
dart build cli -t bin/admin.dart -o build/admin
```

Each gives `bundle/bin/<name>` plus `bundle/lib` (the SQLite library the
cloud never opens). `admin health` asks the local server's `/health`
(exit 0 when ok): the container health check.

## Tests

Run `dart test`, from `apps/cloud`. It needs local PostgreSQL 17; without
it, the database tests are skipped. They use their own
`bula_cloud_test`, `bula_cloud_pay_test` and `bula_cloud_owner_test`
databases (test files run one at a time, see `dart_test.yaml`) and the made-up café
shared with hub_core's tests. Receipts in tests are made up
(`test/fixtures/telebirr-receipt.fixture.html`) and never fetched from the
network.
