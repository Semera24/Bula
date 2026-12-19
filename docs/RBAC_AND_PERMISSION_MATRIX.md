# Bula roles and permissions (RBAC)

Status: **design adopted for build. The owner has not yet confirmed the defaults.** This file answers ChatGPT review 03 (QA-001, QA-003, QA-004). It replaces the earlier role notes in `docs/02_ARCHITECTURE.md` wherever the two disagree.

Source of truth in code: `packages/hub_core/lib/src/authz.dart`. The prototype's Roles screen (`apps/prototype/lib/screens/admin_security_screens.dart`) only displays this table. The hub enforces it.

## 1. Rules

1. **Deny by default.** A command is refused when it has no permission mapped to it. An actor needs a grant for the command, and so does the device it comes from.
2. **Check before the replay lookup.** Authorization runs before the idempotency lookup. A revoked device or a removed role therefore cannot replay a stored success by reusing an old command id.
3. **Never trust client headers.** Role, restaurant and device come from the hub's own records (device token → `DeviceRecord`, staff session → `ActorRecord`). They never come from request fields.
4. **Grants are bounded:**
   - **Y**: allowed in the actor's own restaurant.
   - **D**: allowed only if the owner has given this person an explicit delegation.
   - **O**: own records only. For a waiter, the tables they are assigned to and the orders they submitted.
   - **–**: denied.
5. **Device ceiling.** A device can never do more than its type allows, whoever is signed in on it. See section 3.
6. **No self-escalation.** `staff.set_roles` needs manageStaff (the owner, or a manager the owner delegated it to). Nobody can change their own roles or delegations. A manager can newly grant only roles and permissions they hold themselves; only an owner grants the owner role or changes an owner; an owner may grant any role.
7. **Audit everything that matters.** Every allowed or refused staff command writes an `audit` journal record: actor, device, action, entity, outcome and reason. Payloads, PINs, raw SMS and balances are never written.
8. **Scope what streams send.** Kitchen and display streams carry no money fields (`scopeEventFor`).

## 2. Role × action defaults

| Action | Owner | Manager | Cashier | Waiter | Kitchen | Storekeeper | Accountant | hub_core `Perm` |
|---|---|---|---|---|---|---|---|---|
| Full financial reports | Y | D | – | – | – | – | D | viewFinancialReports |
| Menu and prices | Y | D | – | – | – | – | – | editMenuPrices |
| Staff and permissions | Y | D | – | – | – | – | – | manageStaff |
| Create orders | Y | Y | D | O | – | – | – | createOrder |
| See table occupancy (no amounts) | Y | Y | Y | Y | – | – | – | viewTableOccupancy |
| View/edit a table's bill | Y | Y | Y | O | – | – | – | viewEditSession |
| Kitchen preparation | Y | Y | – | – | Y | – | – | kitchenPrep |
| Confirm served | Y | Y | – | O | – | – | – | confirmServed |
| Take payment / confirm SMS match | Y | D | Y | – | – | – | – | takePayment |
| Approve refunds, voids, returns | Y | D | – | – | – | – | – | approveRefundVoid |
| View tips | Y | D | D | O | – | – | D | viewTips |
| Approve tip payout | Y | D | – | – | – | – | – | approveTipPayout |
| Receive supplies | Y | Y | – | – | D | Y | – | receiveSupplies |
| Enter expenses | Y | Y | D | – | – | D | D | enterExpense |
| Export reports | Y | D | – | – | – | – | D | exportReports |
| Payment account settings | Y | – | – | – | – | – | – | paymentAccountSettings |
| Backup and restore | Y | – | – | – | – | – | – | backupRestore |
| Pair and revoke devices | Y | D | – | – | – | – | – | pairRevokeDevices |
| Audit log | Y | D | – | – | – | – | D | viewAuditLog |

A small café can give one person several roles, for example owner plus cashier. The person's grants are the union of those roles. The device ceiling and owner-only actions still apply.

**Platform operator (Bula as SaaS).** Has subscription, activation and service-health access only. It has no standing access to tenant data. Support access must be opted into by the owner, limited in time, scoped and audited. This lands in BULA-503.

**Guest (QR).** Can see the public menu, plus the currently verified table visit only (QA-012). Guests have no staff or back-office access.

## 3. Device ceilings

| Device type | Highest it may do |
|---|---|
| hub | staff permissions, limited by the signed-in actor's grants |
| POS / staff phone or tablet | the same as hub |
| kitchen display | kitchenPrep only |
| display (TV) | nothing; read-only scoped stream |
| payment phone | submitPaymentEvent only (normalised events, never raw SMS) |

## 4. Command mapping (hub)

`permForCommand()` in `hub.dart`:

- `spike.order_status`:
  - `accepted`, `preparing`, `ready` or `rejected` → kitchenPrep;
  - `served` → confirmServed. A waiter's O grant covers only orders they submitted;
  - `returned` → approveRefundVoid.
- `staff.set_roles` → manageStaff, plus the self-change ban.
- Unknown command → **403 forbidden**, and it is audited.

Behaviour changes from BULA-102:
- a waiter can no longer accept kitchen tickets;
- a manager needs a delegation to revoke devices;
- an unknown command now returns 403 instead of 400.

## 5. Sign-in and session (prototype now, hub in BULA-105)

| Control | Prototype (BULA-103, simulated) | Production (BULA-105) |
|---|---|---|
| Credentials | per-staff 4-digit demo PINs; none shown on screen | per-staff PIN hashed with Argon2id on the hub; the owner has a stronger credential |
| Rate limit | 5 wrong tries → locked 30 s (`DemoRestaurantStore.checkPin`) | same rule, enforced on the hub per staff and device, and audited |
| Inactivity | 3 min without touch → signed out to the sign-in screen | configurable per device type |
| Switch user | account menu → Switch user | the same, and the previous user's state is wiped |
| Owner re-auth | not built | required for backup/restore, payment accounts, roles, pairing |
| Demo launcher | only when built with `BULA_DEMO=true` (`kDemoMode`); hidden otherwise; the `as=` deep link is ignored | not present in production builds |
| Route guard | `accessFor()` → allowed / sign-in / denied screen | the hub rejects the command even if the UI is bypassed |

## 6. Tests (evidence)

`packages/hub_core/test/authz_test.dart` has 33 tests. `dart test` gives 53 of 53 passing in hub_core. They cover:
- revoked device plus a retry with the same id;
- replay after a role is removed;
- another tenant's restaurant id;
- self-grant refused;
- kitchen device asking for finance;
- cashier can settle but cannot change payment accounts;
- a waiter serving another waiter's order;
- payment phone limited to submit only;
- an audit record that holds no payload;
- streams scoped for kitchen and display.

Prototype checks are in `apps/prototype/test/screens_smoke_test.dart`:
- every staff route asks a signed-out user to sign in;
- the role × route denial matrix;
- a waiter sees amounts only for their own tables;
- no demo PIN appears on screen;
- lockout after 5 wrong tries;
- the inactivity lock;
- the owner sees the truthful roles, devices and backup screens.

## 7. Known gaps

- LAN-level 401 and 403 rejections, which happen before a command is parsed, are not audited yet.
- Streams are not yet scoped per actor. Per-waiter filtering needs staff sessions on the hub (BULA-105).
- Because of scoping, kitchen streams now show gaps in sequence numbers. Clients must treat a gap as filtered, not lost (to be documented in the hub client).
- Delegations are a flat set per person. Expiry and time-boxing are not built.
- The owner has not confirmed the defaults. Section 2 stays "proposed" until they do (decision D-21).
