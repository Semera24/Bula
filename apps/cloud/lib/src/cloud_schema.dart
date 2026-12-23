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
  'cloud_0002_subscriptions': '''
-- Guangut operators (not café staff): approve payments, settings.
CREATE TABLE operator_account (
  id TEXT PRIMARY KEY CHECK (id <> ''),
  login TEXT NOT NULL UNIQUE CHECK (login <> '' AND login = lower(login)),
  display_name TEXT NOT NULL CHECK (display_name <> ''),
  role TEXT NOT NULL CHECK (role IN ('admin', 'viewer')),
  password_hash TEXT NOT NULL CHECK (password_hash LIKE 'pbkdf2-sha256\$%'),
  failed_logins INTEGER NOT NULL DEFAULT 0 CHECK (failed_logins >= 0),
  locked_until TIMESTAMPTZ,
  disabled BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TABLE operator_session (
  token_hash TEXT PRIMARY KEY CHECK (length(token_hash) = 64),
  account_id TEXT NOT NULL REFERENCES operator_account (id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  expires_at TIMESTAMPTZ NOT NULL,
  CHECK (expires_at > created_at)
);
CREATE INDEX operator_session_account ON operator_session (account_id);

-- Bula's company telebirr receiver: only here, never in code (D-35).
CREATE TABLE cloud_setting (
  key TEXT PRIMARY KEY
    CHECK (key IN ('receiver_name', 'receiver_number', 'max_age_days')),
  value TEXT NOT NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_by TEXT NOT NULL
);

CREATE TABLE sub_plan (
  id TEXT PRIMARY KEY CHECK (id ~ '^[a-z0-9-]{1,32}\$'),
  months INTEGER NOT NULL CHECK (months BETWEEN 1 AND 24),
  amount_santim BIGINT NOT NULL CHECK (amount_santim > 0),
  active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
-- A paid amount must name exactly one plan.
CREATE UNIQUE INDEX sub_plan_active_amount ON sub_plan (amount_santim)
  WHERE active;

-- A telebirr payment pasted on /pay. Only the transaction number is kept
-- from what the payer pasted; never the SMS, the payer's name or balance.
CREATE TABLE sub_payment (
  id BIGSERIAL PRIMARY KEY,
  txn TEXT NOT NULL UNIQUE CHECK (txn ~ '^[A-Z0-9]{8,14}\$'),
  claim_hash TEXT NOT NULL UNIQUE CHECK (length(claim_hash) = 64),
  code_hash TEXT NOT NULL UNIQUE CHECK (length(code_hash) = 64),
  status TEXT NOT NULL
    CHECK (status IN ('waiting', 'flagged', 'verified', 'rejected')),
  how TEXT CHECK (how IN ('receipt', 'operator')),
  plan_id TEXT REFERENCES sub_plan (id),
  months INTEGER CHECK (months BETWEEN 1 AND 24),
  amount_santim BIGINT CHECK (amount_santim > 0),
  paid_at TIMESTAMPTZ,
  reason_code TEXT,
  reason TEXT,
  tries INTEGER NOT NULL DEFAULT 0 CHECK (tries >= 0),
  created_at TIMESTAMPTZ NOT NULL,
  checked_at TIMESTAMPTZ,
  decided_at TIMESTAMPTZ,
  decided_by TEXT,
  CHECK ((status = 'verified') = (months IS NOT NULL AND how IS NOT NULL)),
  CHECK ((status IN ('verified', 'rejected')) = (decided_at IS NOT NULL))
);
CREATE INDEX sub_payment_status ON sub_payment (status, created_at);

-- One-time codes that add months to a café. Only their hash is stored.
CREATE TABLE activation_code (
  code_hash TEXT PRIMARY KEY CHECK (length(code_hash) = 64),
  months INTEGER NOT NULL CHECK (months BETWEEN 1 AND 24),
  source TEXT NOT NULL CHECK (source IN ('payment', 'operator')),
  payment_id BIGINT UNIQUE REFERENCES sub_payment (id),
  note TEXT CHECK (length(note) <= 200),
  created_at TIMESTAMPTZ NOT NULL,
  created_by TEXT NOT NULL,
  used_at TIMESTAMPTZ,
  used_by_tenant TEXT REFERENCES tenant (id),
  used_by_account TEXT,
  cancelled_at TIMESTAMPTZ,
  CHECK ((used_at IS NULL) = (used_by_tenant IS NULL)),
  CHECK ((source = 'payment') = (payment_id IS NOT NULL)),
  CHECK (used_at IS NULL OR cancelled_at IS NULL)
);

CREATE TABLE tenant_subscription (
  tenant_id TEXT PRIMARY KEY REFERENCES tenant (id),
  paid_until TIMESTAMPTZ NOT NULL,
  updated_at TIMESTAMPTZ NOT NULL
);

-- Google Play: anyone may ask for an account to be deleted. The contact is
-- masked once handled, and handled requests are removed after 90 days.
CREATE TABLE deletion_request (
  id BIGSERIAL PRIMARY KEY,
  contact TEXT NOT NULL CHECK (length(contact) BETWEEN 1 AND 200),
  cafe TEXT CHECK (length(cafe) <= 200),
  reason TEXT CHECK (length(reason) <= 500),
  status TEXT NOT NULL DEFAULT 'new'
    CHECK (status IN ('new', 'done', 'dismissed')),
  created_at TIMESTAMPTZ NOT NULL,
  done_at TIMESTAMPTZ,
  done_by TEXT,
  CHECK ((status = 'new') = (done_at IS NULL))
);
CREATE INDEX deletion_request_status ON deletion_request (status, created_at);
''',
  // Accounts managed from the web: the owner adds staff accounts, operators
  // add operators. New and reset accounts must choose their own password.
  'cloud_0003_accounts': '''
ALTER TABLE web_account ADD COLUMN must_change_password BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE web_account ADD COLUMN last_login_at TIMESTAMPTZ;
ALTER TABLE web_account ADD COLUMN created_by TEXT;
ALTER TABLE operator_account ADD COLUMN must_change_password BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE operator_account ADD COLUMN last_login_at TIMESTAMPTZ;
ALTER TABLE operator_account ADD COLUMN created_by TEXT;

-- A login is looked up before the café is known (sign-in), so anyone may
-- read; adding, changing and deleting only inside the café the transaction
-- is set to. Not FORCEd: the owner role (admin.dart) works across cafés.
ALTER TABLE web_account ENABLE ROW LEVEL SECURITY;
CREATE POLICY web_account_read ON web_account FOR SELECT USING (true);
CREATE POLICY web_account_add ON web_account FOR INSERT
  WITH CHECK (tenant_id = current_setting('bula.tenant_id', true));
CREATE POLICY web_account_change ON web_account FOR UPDATE
  USING (tenant_id = current_setting('bula.tenant_id', true))
  WITH CHECK (tenant_id = current_setting('bula.tenant_id', true));
CREATE POLICY web_account_remove ON web_account FOR DELETE
  USING (tenant_id = current_setting('bula.tenant_id', true));
''',
  // Free trial for new cafés and renewal reminders (2026-12-23, owner:
  // one plan, 14 days, reminders only). Expiry never locks records.
  'cloud_0004_service': '''
ALTER TABLE cloud_setting DROP CONSTRAINT cloud_setting_key_check;
ALTER TABLE cloud_setting ADD CONSTRAINT cloud_setting_key_check
  CHECK (key IN ('receiver_name', 'receiver_number', 'max_age_days',
    'trial_days', 'remind_days'));
-- trial_until: the end of the free trial the café was given, if any.
-- paid_once: an activation code was ever used. Rows made before this
-- migration came only from codes.
ALTER TABLE tenant_subscription ADD COLUMN trial_until TIMESTAMPTZ;
ALTER TABLE tenant_subscription ADD COLUMN paid_once BOOLEAN NOT NULL DEFAULT false;
UPDATE tenant_subscription SET paid_once = true;
CREATE INDEX tenant_subscription_until ON tenant_subscription (paid_until);
''',
};

/// What the API role may do. Business tables: read and write (row-level
/// security limits each request to its tenant); reference tables: read
/// only. Accounts: add, delete and change the listed columns (never the
/// login or the café); café accounts only inside the request's café
/// (row-level security, cloud_0003).
String apiGrants(String role) =>
    '''
GRANT USAGE ON SCHEMA public TO $role;
GRANT SELECT, INSERT, UPDATE ON ALL TABLES IN SCHEMA public TO $role;
REVOKE INSERT, UPDATE ON rbac_grant, device_ceiling, schema_version, tenant,
  branch, cloud_migration, web_account, hub_credential FROM $role;
GRANT INSERT, DELETE ON web_account TO $role;
GRANT UPDATE (display_name, role, staff_id, password_hash, disabled,
  must_change_password, failed_logins, locked_until, last_login_at)
  ON web_account TO $role;
GRANT DELETE ON web_session TO $role;
REVOKE INSERT, UPDATE ON operator_account FROM $role;
GRANT INSERT, DELETE ON operator_account TO $role;
GRANT UPDATE (display_name, role, password_hash, disabled,
  must_change_password, failed_logins, locked_until, last_login_at)
  ON operator_account TO $role;
GRANT DELETE ON operator_session, deletion_request TO $role;
GRANT USAGE ON ALL SEQUENCES IN SCHEMA public TO $role;
''';
