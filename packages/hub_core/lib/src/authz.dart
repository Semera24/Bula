/// Role / action / scope authorization (RBAC), enforced by the hub.
///
/// Source: docs/reviews/Bula_Review_03/docs/RBAC_AND_PERMISSION_MATRIX.md
/// ("proposed defaults, owner to confirm"). Deny by default: an action, role
/// or device role that is not listed here is denied.
library;

/// Device roles (docs/phase0/02 §3). Serialized by name: only add values.
enum DeviceRole {
  hub,
  pos,
  kitchen,
  paymentPhone,

  /// Kitchen TV: read-only kitchen-scoped display, sends no commands.
  display,
}

/// Staff roles (docs/01 actors). Serialized by name: only add values.
enum StaffRole {
  owner,
  manager,
  waiter,
  cashier,
  kitchen,
  storekeeper,
  accountant,
}

/// Action catalogue: one value per row of the RBAC matrix, plus
/// [submitPaymentEvent] for the payment ingestion device.
enum Perm {
  viewFinancialReports,
  editMenuPrices,
  manageStaff,
  createOrder,
  viewTableOccupancy,
  viewEditSession,
  kitchenPrep,
  confirmServed,
  takePayment,
  approveRefundVoid,
  viewTips,
  approveTipPayout,
  receiveSupplies,
  enterExpense,
  exportReports,
  paymentAccountSettings,
  backupRestore,
  pairRevokeDevices,
  viewAuditLog,

  /// Not a staff action: only a [DeviceRole.paymentPhone] device may use it,
  /// and no staff role grants it.
  submitPaymentEvent,
}

/// Matrix cell. Y = [allow], D = [delegated] (needs an explicit delegation
/// for that [Perm] on the actor), O = [own] (own records / assigned table
/// only), – = [deny].
enum Grant { deny, own, delegated, allow }

const _y = Grant.allow;
const _d = Grant.delegated;
const _o = Grant.own;

/// The RBAC matrix. A missing role or perm means [Grant.deny].
const Map<Perm, Map<StaffRole, Grant>> rbacMatrix = {
  Perm.viewFinancialReports: {
    StaffRole.owner: _y,
    StaffRole.manager: _d,
    StaffRole.accountant: _d,
  },
  Perm.editMenuPrices: {StaffRole.owner: _y, StaffRole.manager: _d},
  Perm.manageStaff: {StaffRole.owner: _y, StaffRole.manager: _d},
  Perm.createOrder: {
    StaffRole.owner: _y,
    StaffRole.manager: _y,
    StaffRole.cashier: _d,
    StaffRole.waiter: _o,
  },
  Perm.viewTableOccupancy: {
    StaffRole.owner: _y,
    StaffRole.manager: _y,
    StaffRole.cashier: _y,
    StaffRole.waiter: _y,
  },
  Perm.viewEditSession: {
    StaffRole.owner: _y,
    StaffRole.manager: _y,
    StaffRole.cashier: _y,
    StaffRole.waiter: _o,
  },
  Perm.kitchenPrep: {
    StaffRole.owner: _y,
    StaffRole.manager: _y,
    StaffRole.kitchen: _y,
  },
  Perm.confirmServed: {
    StaffRole.owner: _y,
    StaffRole.manager: _y,
    StaffRole.waiter: _o,
  },
  Perm.takePayment: {
    StaffRole.owner: _y,
    StaffRole.manager: _d,
    StaffRole.cashier: _y,
  },
  Perm.approveRefundVoid: {StaffRole.owner: _y, StaffRole.manager: _d},
  Perm.viewTips: {
    StaffRole.owner: _y,
    StaffRole.manager: _d,
    StaffRole.cashier: _d,
    StaffRole.waiter: _o,
    StaffRole.accountant: _d,
  },
  Perm.approveTipPayout: {StaffRole.owner: _y, StaffRole.manager: _d},
  Perm.receiveSupplies: {
    StaffRole.owner: _y,
    StaffRole.manager: _y,
    StaffRole.kitchen: _d,
    StaffRole.storekeeper: _y,
  },
  Perm.enterExpense: {
    StaffRole.owner: _y,
    StaffRole.manager: _y,
    StaffRole.cashier: _d,
    StaffRole.storekeeper: _d,
    StaffRole.accountant: _d,
  },
  Perm.exportReports: {
    StaffRole.owner: _y,
    StaffRole.manager: _d,
    StaffRole.accountant: _d,
  },
  Perm.paymentAccountSettings: {StaffRole.owner: _y},
  Perm.backupRestore: {StaffRole.owner: _y},
  Perm.pairRevokeDevices: {StaffRole.owner: _y, StaffRole.manager: _d},
  Perm.viewAuditLog: {
    StaffRole.owner: _y,
    StaffRole.manager: _d,
    StaffRole.accountant: _d,
  },
};

/// Device ceiling: the most a device role can ever do, whatever the actor.
/// [DeviceRole.hub] and [DeviceRole.pos] carry staff actions, still subject
/// to the actor's grants. A missing device role means no commands at all.
final Map<DeviceRole, Set<Perm>> deviceCeiling = {
  DeviceRole.hub: _staffPerms,
  DeviceRole.pos: _staffPerms,
  DeviceRole.kitchen: const {Perm.kitchenPrep},
  DeviceRole.paymentPhone: const {Perm.submitPaymentEvent},
  DeviceRole.display: const {},
};

final Set<Perm> _staffPerms = {
  for (final p in Perm.values)
    if (p != Perm.submitPaymentEvent) p,
};

class DeviceRecord {
  DeviceRecord({
    required this.id,
    required this.tenantId,
    required this.branchId,
    required this.role,
    required this.tokenHash,
    this.revoked = false,
    this.label,
  });

  /// Human name shown to the owner ("Kitchen tablet"); defaults to [id].
  final String? label;

  final String id;
  final String tenantId;
  final String branchId;
  final DeviceRole role;
  final String tokenHash;
  bool revoked;

  Map<String, Object?> toJson() => {
    'id': id,
    'tenant_id': tenantId,
    'branch_id': branchId,
    'role': role.name,
    'token_hash': tokenHash,
    if (label != null) 'label': label,
  };

  static DeviceRecord fromJson(Map<String, Object?> j) => DeviceRecord(
    id: j['id']! as String,
    tenantId: j['tenant_id']! as String,
    branchId: j['branch_id']! as String,
    role: DeviceRole.values.byName(j['role']! as String),
    tokenHash: j['token_hash']! as String,
    label: j['label'] as String?,
  );
}

class ActorRecord {
  const ActorRecord({
    required this.id,
    required this.tenantId,
    required this.roles,
    this.delegations = const {},
    this.name,
  });

  /// Display name; defaults to [id].
  final String? name;

  final String id;
  final String tenantId;
  final Set<StaffRole> roles;

  /// Perms this actor may use where their role only has D (delegated).
  final Set<Perm> delegations;

  Map<String, Object?> toJson() => {
    'id': id,
    'tenant_id': tenantId,
    'roles': [for (final r in roles) r.name],
    'delegations': [for (final p in delegations) p.name],
    if (name != null) 'name': name,
  };

  /// Old journals have no `delegations` key: that means none.
  static ActorRecord fromJson(Map<String, Object?> j) => ActorRecord(
    id: j['id']! as String,
    tenantId: j['tenant_id']! as String,
    roles: {
      for (final r in (j['roles']! as List<Object?>))
        StaffRole.values.byName(r! as String),
    },
    delegations: {
      for (final p in (j['delegations'] as List<Object?>? ?? const []))
        Perm.values.byName(p! as String),
    },
    name: j['name'] as String?,
  );
}

/// What an actor effectively has for [perm], combining all their roles:
/// any Y wins; a D counts as Y only with the matching delegation; otherwise
/// any O gives own-only; otherwise deny.
Grant effectiveGrant(ActorRecord actor, Perm perm) {
  final row = rbacMatrix[perm] ?? const <StaffRole, Grant>{};
  final cells = [for (final r in actor.roles) row[r] ?? Grant.deny];
  if (cells.contains(Grant.allow)) return Grant.allow;
  if (cells.contains(Grant.delegated) && actor.delegations.contains(perm)) {
    return Grant.allow;
  }
  if (cells.contains(Grant.own)) return Grant.own;
  if (cells.contains(Grant.delegated)) return Grant.delegated; // unmet
  return Grant.deny;
}

class AuthzDecision {
  const AuthzDecision._(this.allowed, this.reason);
  const AuthzDecision.allow(String reason) : this._(true, reason);
  const AuthzDecision.deny(String reason) : this._(false, reason);

  final bool allowed;

  /// Short machine-readable reason. Never contains payloads or secrets.
  final String reason;

  @override
  String toString() => '${allowed ? 'allow' : 'deny'}($reason)';
}

/// Pure authorization check. [tenantId] is the hub's tenant: a device or
/// actor of another tenant is denied. [resourceOwnerActorId] is the actor
/// who owns the record, used when the actor's grant is O (own only).
AuthzDecision authorize({
  required ActorRecord? actor,
  required DeviceRecord device,
  required Perm perm,
  String? tenantId,
  String? resourceOwnerActorId,
}) {
  if (device.revoked) return const AuthzDecision.deny('device_revoked');
  if (tenantId != null && device.tenantId != tenantId) {
    return const AuthzDecision.deny('device_tenant_mismatch');
  }
  final ceiling = deviceCeiling[device.role] ?? const <Perm>{};
  if (!ceiling.contains(perm)) {
    return AuthzDecision.deny('device_role_${device.role.name}_ceiling');
  }
  // Device-only action: the payment phone submits normalised payment events
  // with no staff actor.
  if (perm == Perm.submitPaymentEvent) {
    return const AuthzDecision.allow('device_payment_submit');
  }
  if (actor == null) return const AuthzDecision.deny('unknown_actor');
  if (tenantId != null && actor.tenantId != tenantId) {
    return const AuthzDecision.deny('actor_tenant_mismatch');
  }
  switch (effectiveGrant(actor, perm)) {
    case Grant.allow:
      return const AuthzDecision.allow('role_grant');
    case Grant.own:
      if (resourceOwnerActorId != null && resourceOwnerActorId == actor.id) {
        return const AuthzDecision.allow('own_record');
      }
      return const AuthzDecision.deny('not_own_record');
    case Grant.delegated:
      return const AuthzDecision.deny('delegation_required');
    case Grant.deny:
      return const AuthzDecision.deny('role_not_allowed');
  }
}
