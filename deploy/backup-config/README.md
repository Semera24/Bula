# deploy/backup-config (on the server only)

Mounted read-only into the backup job as `/config`. Its files are not in
Git (see `.gitignore`).

- `backup-public-key.asc`: the owner's backup PUBLIC key. The server
  encrypts with it and cannot decrypt.
- `rclone.conf`: the off-server storage login (Backblaze B2 or
  Cloudflare R2). Secret. Use a key that may only write to the backup
  bucket, not delete.

How to make them: `docs/DEPLOY.md`.
