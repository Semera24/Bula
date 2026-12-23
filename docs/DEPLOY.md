# Deploying the Bula cloud (W4, Phase 3)

How Bula runs on the production VPS it shares with Weraje Ale. The VPS is
in Ethiopia: Zergaw 2 vCPU / 4 GB / 60 GB / 10 Mbps first (D-38).

Steps marked **owner** need the owner (buying, keys, passwords). Nothing
here has run on a real server yet: Phase 4 runs it on a one-month trial
server first.

## What runs

```
internet ──443──▶ Caddy (deploy/server/caddy: the only published ports, 80 and 443)
                    │  Docker network "web"
                    ├──▶ bula-api   (port 8080, not published) ── bula-internal ──▶ bula-db (PostgreSQL 17)
                    ├──▶ Weraje Ale (its own deployment; template in caddy/sites)
                    └──▶ files.<domain>: APK downloads from /srv/files (resumable)

cron, nightly ─▶ bula-backup: pg_dump → gpg → /opt/bula/backups
owner's Mac, daily ─▶ pulls /opt/bula/backups (deploy/server/pull-backups.sh)
cron, every 5 min ─▶ deploy/server/monitor.sh (health, disk, memory, backups, certificates)
```

| File | What |
|---|---|
| `apps/cloud/Dockerfile` | the API image. Dart 3.14.3 builds native binaries; Debian slim runs them as user 10001 |
| `deploy/compose.yaml` | `bula-db`, `bula-api`, `bula-backup` (only with `--profile backup`). **No build on the server.** |
| `deploy/compose.build.yaml` | build settings, used only on the build machine |
| `deploy/build-images.sh` | on the Mac: builds the images, packs them with the deploy files, writes checksums |
| `deploy/server/install.sh` | on the server: checks, loads, backs up, switches, waits for health, rolls back on failure |
| `deploy/server/harden.sh` | once, on a new server: admin user, SSH keys only, firewall, automatic security updates, fail2ban, Docker, swap |
| `deploy/server/caddy/` | the shared Caddy: `Caddyfile`, `sites/bula.caddy`, `sites/files.caddy`, a Weraje template |
| `deploy/server/monitor.sh` | the 5-minute checks and alerts; settings in `/etc/bula-monitor.conf` |
| `deploy/server/pull-backups.sh` | on the owner's Mac: daily copy of the encrypted backups |
| `deploy/db-init/01-api-role.sh` | once, on a new database: the API role (login only, no superuser, no BYPASSRLS) |
| `deploy/backup/` | the backup image, `backup.sh`, `restore.sh`, `test-backup.sh` |
| `deploy/.env.example`, `deploy/server/caddy/.env.example`, `deploy/server/monitor.conf.example` | settings to copy (the copies are never committed) |

The API container runs read-only, with no Linux capabilities and no
privilege escalation, at most 512 MB of memory and 200 processes. Its
health check is `admin health`. At start it applies any missing migrations
as the tables' owner, then serves requests as the API role.

**No source code on the server.** The server gets built images and the
`deploy/` files only, never the repository or its history. Its root user
or the provider can still read what runs there; see the audit's section on
protecting source code.

## Hosting day

### 1. Server and names (owner)

1. Buy the VPS (Ubuntu 24.04 LTS, monthly contract) and the domain.
2. DNS `A` records pointing at the VPS: `bula.<domain>`,
   `files.<domain>`, `weraje.<domain>`.
3. On the Mac, if there is no SSH key yet: `ssh-keygen -t ed25519`.
   Put the public key (`~/.ssh/id_ed25519.pub`) on the VPS, using the
   provider's panel or `ssh-copy-id root@<server>`.

### 2. Harden (once)

```
scp deploy/server/harden.sh root@<server>:
ssh root@<server> 'ADMIN_USER=guangut bash harden.sh'
```

Keep that session or the provider's console open. In a new terminal:
`ssh guangut@<server>` must work and `ssh root@<server>` must be refused.
From here on, everything is done as the admin user with `sudo`.

### 3. Caddy (once)

```
# on the Mac
scp -r deploy/server/caddy guangut@<server>:/opt/bula/
# on the server
cd /opt/bula/caddy && cp .env.example .env && chmod 600 .env && nano .env
docker compose up -d
docker compose logs -f   # wait for "certificate obtained" for each name
```

Weraje Ale is added later by its own deployment work
(`sites/weraje.caddy.example`). Not before its Phase 1 fixes are in.

### 4. Bula settings (once)

```
mkdir -p /opt/bula/deploy && cd /opt/bula/deploy
# copy .env.example from the release (step 5) or the repository
cp .env.example .env && chmod 600 .env && nano .env
```

Fill in two different long random passwords (`openssl rand -base64 32`)
and `BULA_PUBLIC_URL=https://bula.<domain>`. Put the owner's backup
**public** key in `/opt/bula/deploy/backup-config/backup-public-key.asc`
(next section).

`compose.yaml` sets `BULA_PRODUCTION=true`. The API then refuses to start,
naming the setting but never its value, when cookies are not HTTPS-only,
`BULA_PUBLIC_URL` is not `https://`, `BULA_API_PASSWORD` is shorter than
16 characters, the API login is the tables' owner, or `BULA_TRUST_PROXY` is
off. Fix `.env`; do not turn the check off.

### 5. Release: build on the Mac, install on the server

```
# on the Mac, from the repository root, at the commit to release
deploy/build-images.sh
scp dist/*<version>* guangut@<server>:/opt/bula/incoming/
# on the server
sudo /opt/bula/deploy/server/install.sh <version>
```

The first time, unpack the deploy files before the first install:
`tar -xzf /opt/bula/incoming/bula-deploy-<version>.tar.gz -C /opt/bula`.

`install.sh`:
- checks the checksums, so a broken or changed upload is refused before
  anything loads;
- unpacks the deploy files (keeping `.env` and the keys) and loads the
  images;
- **backs up the database with the running version**;
- switches `BULA_VERSION` and waits up to 2 minutes for the API to be
  healthy;
- if it is not healthy, **puts the previous version back** and says so.

It keeps the three newest image versions. Tested without Docker by
`deploy/server/test-install.sh`: first install, upgrade with backup first,
an unhealthy version rolled back, a tampered upload refused.

The first upload carries the PostgreSQL, Caddy and backup images too, so
the server downloads nothing from abroad: an estimated 250 MB, about 3.5
minutes at 10 Mbps. Everyday releases use `deploy/build-images.sh
--api-only`: only the API image, an estimated 40 MB. The installer keeps
the running backup image. Both sizes are estimates; Phase 4 measures them
on the Mac.

### 6. Check

- `curl https://bula.<domain>/health` gives `{"status":"ok"}`.
- **telebirr from the VPS** (the receipt page may refuse some networks):
  `curl -sS -o /dev/null -w '%{http_code}\n'
  https://transactioninfo.ethiotelecom.et/receipt/AAAAAAAAAA`. Any HTTP
  answer, even 404, means it is reachable. A timeout means every payment
  will wait for an operator: tell the owner before opening `/pay`.

### 7. First accounts

Passwords come from `BULA_NEW_PASSWORD`, never on the command line.

```
cd /opt/bula/deploy
read -rs BULA_NEW_PASSWORD && export BULA_NEW_PASSWORD
docker compose exec -e BULA_NEW_PASSWORD bula-api /app/admin/bin/admin add-operator <email> "<name>" admin
unset BULA_NEW_PASSWORD
```

Then sign in at `/admin`, set Bula's own telebirr receiver and the plans,
and check **Free trial and reminders** (default: 14 free days for a new
café, reminders from 7 days before the end).
Cafés: `create-cafe`, `add-owner` and `add-hub` the same way. A café gets
the free trial when `create-cafe` runs. There is no
web page that creates the first administrator.

### 8. Backups, monitoring

See the next two sections. Then run the restore check.

## Backups

**What:** every night, a full `pg_dump` of the Bula database (custom
format, compressed), encrypted with gpg for the owner's **public** key,
into `/opt/bula/backups` on the server (kept 14 days,
`BULA_BACKUP_KEEP_DAYS`).

**Where copies go (D-38: in Ethiopia):**
1. **The owner's Mac** pulls the new files every day
   (`deploy/server/pull-backups.sh`) and never deletes them. Keep its disk
   encrypted (FileVault).
2. Optional: a second Ethiopian provider over SFTP with rclone
   (`BULA_BACKUP_REMOTE`, `deploy/backup-config/README.md`).

Foreign storage is not used for production backups, even encrypted.

**Why a public key:** the server can make backups but cannot open them.
Someone who breaks into the server, or into the copies, gets encrypted
files only. The private key stays with the owner, offline. Lose it and the
backups are useless: keep two copies (a USB stick in a safe place, and a
printed or password-manager copy).

**Records kept:** the café's books stay for the legal period (D-35). The
dump holds the whole database, so backup retention never deletes books
the database still keeps.

### Once: the backup key (owner, on the Mac)

```
gpg --quick-gen-key "Bula backups <owner email>" rsa4096 encrypt never
gpg --armor --export "Bula backups" > backup-public-key.asc
gpg --armor --export-secret-keys "Bula backups" > bula-backup-PRIVATE.asc
```

gpg asks for a passphrase: use a strong one and keep it with the private
key copies. Only `backup-public-key.asc` goes to the server, into
`/opt/bula/deploy/backup-config/` (git-ignored).

### Nightly (server)

`sudo crontab -e` (00:15 UTC is 03:15 in Addis):

```
15 0 * * * cd /opt/bula/deploy && docker compose --profile backup run --rm bula-backup >> /var/log/bula-backup.log 2>&1
```

### Daily pull (owner's Mac)

`crontab -e` on the Mac, at 10:30 Addis time:

```
30 7 * * * /path/to/Bula/deploy/server/pull-backups.sh guangut@<server> >> ~/BulaBackups/pull.log 2>&1
```

It warns when the newest backup is more than a day old. The server's
monitor warns too.

### Restore

Never into the live database: `restore.sh` refuses a database name that
already exists.

On the owner's computer, or on the VPS temporarily (delete the private key
file afterwards):

```
BULA_BACKUP_SECRET_KEY=bula-backup-PRIVATE.asc \
  restore.sh bula-<time>.dump.gpg bula_restored
```

In the container: `docker compose --profile backup run --rm -v
"$PWD/restore:/restore" --entrypoint restore.sh -e
BULA_BACKUP_SECRET_KEY=/restore/bula-backup-PRIVATE.asc bula-backup
/restore/bula-<time>.dump.gpg bula_restored`. It prints the schema
version, the number of tables, cafés and synced events.

To make the restored copy live: stop `bula-api`, rename the databases
(`ALTER DATABASE`), start `bula-api`. The café hubs notice within 15
minutes that the cloud is behind them and send the missing events again
(Phase 2 uploader, tested with a real dump and restore).

### Restore check

`deploy/backup/test-backup.sh <database>`:
1. makes a throwaway key and backs up the database;
2. checks the file cannot be opened without the key and holds no plain
   text;
3. restores it into a new database and compares every table (row count
   and checksum);
4. drops the copy.

It runs in `scripts/check.ps1` against the made-up café. On the VPS, run
it on hosting day, and once a month with a real backup file and the real
private key.

## Monitoring

```
sudo cp /opt/bula/deploy/server/monitor.conf.example /etc/bula-monitor.conf
sudo chmod 600 /etc/bula-monitor.conf && sudo nano /etc/bula-monitor.conf
sudo crontab -e
*/5 * * * * /opt/bula/deploy/server/monitor.sh >> /var/log/bula-monitor.log 2>&1
```

Every 5 minutes it checks:
- both apps' `/health` through their public HTTPS names;
- disk use (80%) and memory available (15%);
- unhealthy or restarting containers;
- backup age (26 hours);
- certificates valid at least 14 more days.

It alerts through `ALERT_CMD` when the problems change, and once a day
while they stay. Messages hold no customer data. Tested by
`deploy/server/test-monitor.sh`.

From outside the server: an uptime check of `https://bula.<domain>/health`
every few minutes, from the owner's phone or any uptime service. It sees
only the health answer.

## Updating

As step 5, with the new commit: `deploy/build-images.sh --api-only`,
upload, `install.sh`. The installer backs up first and rolls back an
unhealthy version.

A migration is not undone by a rollback: restore the backup the installer
made, as in Restore.

## App downloads (files.&lt;domain&gt;)

Put release APKs in `/srv/files` (for example
`/srv/files/bula/bula-staff-0.2.0-arm64-v8a.apk`, from
`scripts/build_release.ps1`). They are served by Caddy:
- downloads resume where they stopped;
- they are cached a week;
- there are no folder listings;
- the access log has no query strings and masked addresses.

This keeps big downloads out of the APIs. They still share the server's
bandwidth: release updates in stages, and move `files.<domain>` to other
bandwidth if downloads slow the apps down (Phase 4 measures it).

## Not tested yet (Phase 4, on the trial server)

- `docker build`, `docker compose`, Caddy and the certificates. The laptop
  has no Docker (D-35); the image's binaries were built and run with
  `dart build cli` instead.
- `harden.sh` on a real Ubuntu 24.04. Only its syntax was checked here.
- `pull-backups.sh` against a real server, and rclone over SFTP.

What was tested on the laptop:
- `install.sh` and `monitor.sh`, with stand-ins for Docker and the server
  (including an `--api-only` release);
- `backup.sh`, `restore.sh` and the restore check, with PostgreSQL 17 and
  gpg 2.4;
- the database init script;
- an obfuscated release build with its symbols kept outside the app.
