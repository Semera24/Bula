# RBAC proposed defaults (owner to confirm)
Y = allowed within own restaurant; D = explicit delegation, scoped; O = assigned table/own records only; – = denied. Roles can be combined for small cafés; sensitive approval controls still apply.

| Action | Owner | Manager | Cashier | Waiter | Kitchen | Storekeeper | Accountant |
|---|---|---|---|---|---|---|---|
| Full financial reports | Y | D | – | – | – | – | D |
| Menu and prices | Y | D | – | – | – | – | – |
| Staff and permissions | Y | D | – | – | – | – | – |
| Create orders | Y | Y | D | O | – | – | – |
| View all table occupancy only | Y | Y | Y | Y | – | – | – |
| View/edit assigned session | Y | Y | Y | O | – | – | – |
| Kitchen preparation | Y | Y | – | – | Y | – | – |
| Confirm served | Y | Y | – | O | – | – | – |
| Take receipts / confirm SMS allocation | Y | D | Y | – | – | – | – |
| Approve refunds/voids | Y | D | – | – | – | – | – |
| View tips | Y | D | D | O | – | – | D |
| Approve payout | Y | D | – | – | – | – | – |
| Receive supplies | Y | Y | – | – | D | Y | – |
| Enter expenses | Y | Y | D | – | – | D | D |
| Export financial reports | Y | D | – | – | – | – | D |
| Payment account settings | Y | – | – | – | – | – | – |
| Backup/restore | Y | – | – | – | – | – | – |
| Pair/revoke devices | Y | D | – | – | – | – | – |
| Audit logs | Y | D | – | – | – | – | D |

Platform administrator: SaaS subscription, activation and service health only; exceptional support access opt-in, time limited, audited, least privileged.
Guest: public menu; active verified current table visit only; no staff or financial back-office access. Payment ingestion device: authenticated submit-only normalized payment events; no broader staff access. TV: read-only kitchen scoped display, no financial info.
Authorization on every command/read/stream, BEFORE returning idempotent stored responses; role + restaurant + session/table + device + workflow-state. Deny by default; avoid granting permission to self beyond delegated ceiling. Revoke active sessions on privilege change locally; define offline cloud role changes and stale grant expiry. No client-trusting role headers. Sensitive owner actions reauthenticate. Log actor, device, action, entity, outcome and reason without secrets/raw SMS.
Shared tablet: fast PIN login, lock/switch affordance, rate limiting, secure hash, per-user state wipe. Owner stronger credentials. No hardcoded universal PIN.
Tests: guest/direct routes denied; waitress cannot read/change another bill via command or stream; kitchen can't request finance; cashier may settle but not change bank accounts; revoked device and same-id retry unauthorized; other restaurant IDs denied; combined role grants bounded; owner reauth restore.
