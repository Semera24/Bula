/// Cloud-only tables: never on the hub, never synced.
///
/// They are read before the tenant is known (a sign-in looks up the login,
/// a hub request looks up its token), so they do not use row-level
/// security. The API role gets only the rights listed in [apiGrants].
library;

/// Migrations that exist only in the cloud, applied after the shared
/// `db/postgres` files, by name. Never edit one that was applied: add a new
/// one.
const cloudMigrations = <String, String>{
  'cloud_0001_web_auth': '''
CREATE TABLE web_account (
  id TEXT PRIMARY KEY CHECK (id <> ''),
  tenant_id TEXT NOT NULL REFERENCES tenant (id),
  -- The staff_member this account belongs to. No foreign key: the staff row
  -- may reach the cloud later, by sync.
  staff_id TEXT CHECK (staff_id <> ''),
  login TEXT NOT NULL UNIQUE CHECK (login <> '' AND login = lower(login)),
  display_name TEXT NOT NULL CHECK (display_name <> ''),
  role TEXT NOT NULL CHECK (role IN ('owner', 'manager')),
  password_hash TEXT NOT NULL CHECK (password_hash LIKE 'pbkdf2-sha256\$%'),
  failed_logins INTEGER NOT NULL DEFAULT 0 CHECK (failed_logins >= 0),
  locked_until TIMESTAMPTZ,
  disabled BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX web_account_tenant ON web_account (tenant_id);

CREATE TABLE web_session (
  token_hash TEXT PRIMARY KEY CHECK (length(token_hash) = 64),
  account_id TEXT NOT NULL REFERENCES web_account (id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  expires_at TIMESTAMPTZ NOT NULL,
  CHECK (expires_at > created_at)
);
CREATE INDEX web_session_account ON web_session (account_id);
CREATE INDEX web_session_expires ON web_session (expires_at);

CREATE TABLE hub_credential (
  hub_id TEXT PRIMARY KEY CHECK (hub_id <> ''),
  tenant_id TEXT NOT NULL,
  branch_id TEXT NOT NULL,
  token_hash TEXT NOT NULL UNIQUE CHECK (length(token_hash) = 64),
  revoked BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  FOREIGN KEY (tenant_id, branch_id) REFERENCES branch (tenant_id, id)
);
''',
};

/// What the API role may do. Business tables: read and write (row-level
/// security limits each request to its tenant); reference tables and
/// accounts: read only, except the lockout counters and sessions.
String apiGrants(String role) =>
    '''
GRANT USAGE ON SCHEMA public TO $role;
GRANT SELECT, INSERT, UPDATE ON ALL TABLES IN SCHEMA public TO $role;
REVOKE INSERT, UPDATE ON rbac_grant, device_ceiling, schema_version, tenant,
  branch, cloud_migration, web_account, hub_credential FROM $role;
GRANT UPDATE (failed_logins, locked_until) ON web_account TO $role;
GRANT DELETE ON web_session TO $role;
''';
