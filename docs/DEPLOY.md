# Deploying the Bula cloud (W4)

How Bula's cloud runs on the VPS it shares with Weraje Ale (D-35), and how
its backups work. Steps marked **owner** need the owner: buying, keys,
passwords. Nothing here has run on a real server yet; hosting day (step H
of `docs/WERAJE_HANDOVER_PLAN.md`) is when it does.

## What runs

```
internet ──443──▶ Caddy (shared with Weraje Ale, HTTPS)
                    │  Docker network "web"
                    ▼
                 bula-api  (apps/cloud, port 8080, not published)
                    │  network "bula-internal" (no internet)
                    ▼
                 bula-db   (PostgreSQL 17.12, volume bula-db)

cron, nightly ─▶ bula-backup (pg_dump → gpg → /backups and off-server copy)
```

| File | What |
|---|---|
| `apps/cloud/Dockerfile` | the API image: Dart 3.14.3 builds native binaries (`dart build cli`), Debian slim runs them as user 10001. Built from the repository root |
| `.dockerignore` | sends only `apps/cloud` and `packages/hub_core` sources to the build: no secrets, databases or build output |
| `deploy/compose.yaml` | `bula-db`, `bula-api`, and `bula-backup` (only with `--profile backup`) |
| `deploy/db-init/01-api-role.sh` | runs once on a new database: creates the API role (login only; no superuser, no BYPASSRLS) |
| `deploy/Caddyfile.bula` | the site block for the shared Caddy |
| `deploy/backup/` | the backup image, `backup.sh`, `restore.sh`, `test-backup.sh` |
| `deploy/.env.example` | the settings to copy to `deploy/.env` (never committed) |

The API container runs read-only, with no Linux capabilities, no
privilege escalation, 512 MB memory and 200 processes at most. Its health
check is `admin health` (asks `/health`). At start it applies any missing
migrations as the tables' owner, then serves requests as the API role.

## Hosting day

On the VPS (Ubuntu), as the admin user, with Docker and Caddy already set
up for Weraje Ale or set up now.

1. **owner** Buy the VPS and domain (D-35: Contabo, shared). Add a DNS
   `A` record `bula.<domain>` → the VPS address.
2. Firewall: allow only 22, 80, 443 (`ufw allow OpenSSH; ufw allow 80;
   ufw allow 443; ufw enable`). Docker must not publish other ports:
   `compose.yaml` publishes none.
3. Get the code: `git clone https://github.com/Semera24/Bula.git
   /opt/bula && cd /opt/bula`, at the commit to run.
4. Settings: `cd deploy && cp .env.example .env && chmod 600 .env`. Fill
   in two different long random passwords (`openssl rand -base64 32`) and
   `BULA_PUBLIC_URL`. Set `BULA_VERSION` to `git rev-parse --short HEAD`.
5. The shared network, once: `docker network create web` (skip if Weraje
   Ale made it). Caddy's container must be on it.
6. Start: `docker compose up -d --build`. The first build downloads the
   Dart and Debian images and the packages (a few hundred MB, on the
   VPS, not the laptop). Then `docker compose ps`: both healthy.
7. Caddy: add `deploy/Caddyfile.bula` to the shared Caddyfile with the
   real domain; `caddy reload` (or restart Caddy's container).
8. Check: `curl https://bula.<domain>/health` gives `{"status":"ok"}`.
9. **Telebirr from the VPS** (handover: the receipt page may refuse
   foreign servers). On the VPS run
   `curl -sS -o /dev/null -w '%{http_code}\n'
   https://transactioninfo.ethiotelecom.et/receipt/AAAAAAAAAA`. Any
   HTTP answer (even 404) means it is reachable; a timeout means the
   payment check will leave every payment waiting for an operator. If it
   times out, tell the owner before opening `/pay`.
10. First accounts (passwords from `BULA_NEW_PASSWORD`, never on the
    command line):
    ```
    docker compose exec -e BULA_NEW_PASSWORD bula-api \
      /app/admin/bin/admin add-operator <email> "<name>" admin
    ```
    Then sign in at `/admin`, set Bula's own telebirr receiver and the
    plans. Cafés: `create-cafe`, `add-owner`, `add-hub` the same way.
11. Backups: the next section, then the restore check.

## Backups

**What:** every night, a full `pg_dump` of the Bula database (custom
format, compressed), encrypted with gpg for the owner's **public** key.
Kept 14 days on the server (`BULA_BACKUP_KEEP_DAYS`) and copied off the
server with rclone (Backblaze B2 or Cloudflare R2, handover).

**Why a public key:** the server can make backups but cannot open them.
Someone who breaks into the server, or into the storage bucket, gets
encrypted files only. The private key stays with the owner, offline. Lose
it and the backups are useless: keep two copies (a USB stick in a safe
place, and a printed or password-manager copy).

**Records kept:** the café's books stay for the legal period (D-35); the
dump holds the whole database, so the backup retention never deletes
books that the database still keeps.

### Once: the backup key (owner, on the owner's own computer)

```
gpg --quick-gen-key "Bula backups <owner email>" rsa4096 encrypt never
gpg --armor --export "Bula backups" > backup-public-key.asc
gpg --armor --export-secret-keys "Bula backups" > bula-backup-PRIVATE.asc
```

gpg asks for a passphrase: use a strong one and keep it with the private
key copies. Only `backup-public-key.asc` goes to the server, into
`/opt/bula/deploy/backup-config/` (git-ignored).

### Once: the off-server copy (owner buys the storage)

1. Create a bucket (e.g. `bula-backups`) at Backblaze B2 or Cloudflare R2.
   Set a lifecycle rule there: delete files after 90 days, or longer if
   the accountant says so. The server never deletes off-server copies.
2. Create an application key that may **write but not delete** in that
   bucket.
3. On the VPS, write `deploy/backup-config/rclone.conf` (`chmod 600`):
   ```
   [b2]
   type = b2
   account = <key id>
   key = <application key>
   ```
   (R2: `type = s3`, `provider = Cloudflare`, `access_key_id`,
   `secret_access_key`, `endpoint`.)
4. In `deploy/.env`: `BULA_BACKUP_REMOTE=b2:bula-backups`.

### Nightly

`crontab -e` for the admin user (00:15 UTC is 03:15 in Addis):

```
15 0 * * * cd /opt/bula/deploy && docker compose --profile backup run --rm bula-backup >> /var/log/bula-backup.log 2>&1
```

Each run prints the file name and size, old copies removed, and whether
the copy left the server. Without `BULA_BACKUP_REMOTE` it warns every
night. A run that fails leaves no half-written file.

### Restore

Never into the live database. `restore.sh` refuses a database name that
exists.

On the owner's computer, or on the VPS temporarily (delete the private
key file afterwards):

```
BULA_BACKUP_SECRET_KEY=bula-backup-PRIVATE.asc \
  restore.sh bula-<time>.dump.gpg bula_restored
```

In the container: `docker compose --profile backup run --rm -v
"$PWD/restore:/restore" --entrypoint restore.sh -e
BULA_BACKUP_SECRET_KEY=/restore/bula-backup-PRIVATE.asc bula-backup
/restore/bula-<time>.dump.gpg bula_restored`. It prints the schema
version, the number of tables, cafés and synced events. To make the
restored copy live: stop `bula-api`, rename the databases (`ALTER
DATABASE`), start `bula-api`.

### Restore check

`deploy/backup/test-backup.sh <database>` makes a throwaway key, backs up
the database, checks the file cannot be opened without the key and holds
no plain text, restores it into a new database, and compares every table
(row count and checksum). Then it drops the copy.

- On the laptop it runs in `scripts/check.ps1` against the made-up café
  (`bula_cloud_owner_test`): PASS, 33 tables, 370 rows (2026-12-21).
- On the VPS: on hosting day, and then once a month with a real backup
  file and the real private key (restore into `bula_restored`, look at
  the counts, drop it).

## Updating

```
cd /opt/bula && git pull && cd deploy
sed -i "s/^BULA_VERSION=.*/BULA_VERSION=$(git rev-parse --short HEAD)/" .env
docker compose up -d --build bula-api
```

Migrations apply at start; an edited old migration stops the server
(write a new one instead). Run a backup before an update that adds a
migration. To go back: check out the previous commit and run the same
command. A migration is not undone by this: restore the backup taken
before the update.

## Not tested on the laptop

- `docker build` and `docker compose` themselves: the laptop has no
  Docker (D-35). What was tested there: the same `dart build cli`
  commands (the native server answered `/health` and the pages), the
  database init script on local PostgreSQL 17 (role attributes, a
  password with quotes), `backup.sh`, `restore.sh` and the restore check
  with local `pg_dump` 17 and gpg 2.4, and that a restored copy keeps
  forced row-level security on 17 tables and the API role's rights.
- rclone and the B2/R2 upload (no storage bought yet).
- Caddy.
