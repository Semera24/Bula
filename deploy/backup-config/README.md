# deploy/backup-config (on the server only)

Mounted read-only into the backup job as `/config`. Its files are not in
Git (see `.gitignore`).

- `backup-public-key.asc`: the owner's backup PUBLIC key. The server
  encrypts with it and cannot decrypt.
- `rclone.conf` (optional): a second off-server copy, **in Ethiopia**
  (D-38). For example, an SFTP account on a small server at a second
  Ethiopian provider. Secret. That account should be able to add files
  but not delete them. Foreign storage (Backblaze, Cloudflare and the
  like) is not used for production backups: they hold personal data, even
  though encrypted. The first off-server copy is the owner's own computer,
  which pulls the files every day (`deploy/server/pull-backups.sh`).

How to make them: `docs/DEPLOY.md`.
