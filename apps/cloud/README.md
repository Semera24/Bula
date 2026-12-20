# Bula cloud API (W1)

The server the café hubs send their events to, and the owner's web sign-in.
Dart, so it runs hub_core's own schema, money and projection code (D-27,
D-35). Plain `dart:io`; the only new package is the PostgreSQL driver
`postgres` 3.7.2.

Not built yet: the public pages and subscription payments (W2), the owner
dashboard (W3) and the container image (W4).

## Endpoints

| Method and path | Who | What |
|---|---|---|
| `GET /health` | anyone | `{"status":"ok"}` when the database answers with the expected schema, else 503 |
| `POST /api/hub/sync` | a café hub, `Authorization: Bearer <hub token>` | body `{"writer_generation": n, "events": [...]}` (at most 1,000 events, 4 MB). Answer `{"status": "accepted" \| "gap" \| "conflict" \| "staleWriter" \| "unknownBranch", "received_seq": n}`. The hub resends from `received_seq + 1` |
| `POST /api/auth/login` | owner or manager | `{"login", "password"}`. Sets the session cookie |
| `POST /api/auth/logout` | signed in | ends the session |
| `GET /api/me` | signed in | name, role, café |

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
  tokens, passwords, amounts or client addresses.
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

## Database migrations

At start, as the owner role, the server applies whatever is missing:

1. hub_core's generated cloud schema (`db/postgres/0001`–`0003`, the same
   text as in Git);
2. the cloud-only `cloud_0001_web_auth`, which adds `web_account`,
   `web_session` and `hub_credential`.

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
```

## Tests

Run `dart test`, from `apps/cloud`. It needs local PostgreSQL 17; without
it, the database tests are skipped. They use their own
`bula_cloud_test` database and the made-up café shared with hub_core's
tests.
