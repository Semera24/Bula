# The nightly backup job (W4): pg_dump from the same PostgreSQL version as
# the database, gpg to encrypt for the owner's public key, rclone for the
# off-server copy. Run by cron with `docker compose --profile backup run`.
FROM postgres:17.12-bookworm
RUN apt-get update \
 && apt-get install -y --no-install-recommends gnupg rclone ca-certificates \
 && rm -rf /var/lib/apt/lists/* \
 && mkdir -p /backups && chown postgres:postgres /backups
COPY backup.sh restore.sh /usr/local/bin/
RUN chmod 0755 /usr/local/bin/backup.sh /usr/local/bin/restore.sh
USER postgres
ENTRYPOINT ["/usr/local/bin/backup.sh"]
