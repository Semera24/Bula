#!/bin/sh
# Runs once, when the database volume is new (postgres image entrypoint).
# Creates the role the API's requests run as: it can log in and nothing
# more. No superuser, no BYPASSRLS, so row-level security applies to it.
# The server's migrator gives it its table rights.
set -eu
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" \
  -v db="$POSTGRES_DB" -v api_user="$BULA_API_USER" \
  -v api_pw="$BULA_API_PASSWORD" <<'SQL'
CREATE ROLE :"api_user" LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE
  NOREPLICATION NOBYPASSRLS PASSWORD :'api_pw';
REVOKE ALL ON DATABASE :"db" FROM PUBLIC;
GRANT CONNECT ON DATABASE :"db" TO :"api_user";
SQL
