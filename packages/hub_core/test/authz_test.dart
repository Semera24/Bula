import 'dart:io';

import 'package:hub_core/hub_core.dart';
import 'package:test/test.dart';

import 'support/stores.dart';

const tenant = 'tenant-a';
const branch = 'branch-a';

DeviceRecord device(String id, DeviceRole role, {String t = tenant}) =>
    DeviceRecord(
      id: id,
      tenantId: t,
      branchId: branch,
      role: role,
      tokenHash: Hub.hashToken('token-$id'),
    );

const actors = [
  ActorRecord(id: 'owner', tenantId: tenant, roles: {StaffRole.owner}),
  ActorRecord(id: 'mgr', tenantId: tenant, roles: {StaffRole.manager}),
  ActorRecord(
    id: 'mgr-staff',
    tenantId: tenant,
    roles: {StaffRole.manager},
    delegations: {Perm.manageStaff},
  ),
  ActorRecord(id: 'cash', tenantId: tenant, roles: {StaffRole.cashier}),
  ActorRecord(id: 'w1', tenantId: tenant, roles: {StaffRole.waiter}),
  ActorRecord(id: 'w2', tenantId: tenant, roles: {StaffRole.waiter}),
  ActorRecord(id: 'chef', tenantId: tenant, roles: {StaffRole.kitchen}),
  ActorRecord(
    id: 'combo',
    tenantId: tenant,
    roles: {StaffRole.waiter, StaffRole.kitchen},
  ),
  ActorRecord(id: 'alien', tenantId: 'tenant-b', roles: {StaffRole.owner}),
];

void main() {
  group('authorize (pure)', () {
    final pos = device('pos', DeviceRole.pos);
    ActorRecord a(String id) => actors.firstWhere((x) => x.id == id);

    test('the matrix is encoded as in the RBAC doc', () {
      expect(rbacMatrix.keys.toSet(), {
        for (final p in Perm.values)
          if (p != Perm.submitPaymentEvent) p,
      });
      expect(rbacMatrix[Perm.createOrder], {
        StaffRole.owner: Grant.allow,
        StaffRole.manager: Grant.allow,
        StaffRole.cashier: Grant.delegated,
        StaffRole.waiter: Grant.own,
      });
      expect(rbacMatrix[Perm.backupRestore], {StaffRole.owner: Grant.allow});
      expect(rbacMatrix[Perm.paymentAccountSettings], {
        StaffRole.owner: Grant.allow,
      });
      expect(rbacMatrix[Perm.submitPaymentEvent], isNull);
      for (final p in rbacMatrix.keys) {
        expect(rbacMatrix[p]![StaffRole.owner], Grant.allow, reason: '$p');
      }
    });

    test('combined roles get the union and nothing more', () {
      final combo = a('combo');
      // Each actor acting on its own record.
      bool can(ActorRecord x, Perm p) => authorize(
        actor: x,
        device: pos,
        perm: p,
        tenantId: tenant,
        resourceOwnerActorId: x.id,
      ).allowed;
      for (final p in Perm.values) {
        final waiter = can(a('w1'), p);
        final chef = can(a('chef'), p);
        final got = can(combo, p);
        expect(got, waiter || chef, reason: '$p');
      }
      expect(effectiveGrant(combo, Perm.kitchenPrep), Grant.allow);
      expect(effectiveGrant(combo, Perm.createOrder), Grant.own);
      // Kitchen has D for receiveSupplies: still needs the delegation.
      expect(effectiveGrant(combo, Perm.receiveSupplies), Grant.delegated);
      expect(effectiveGrant(combo, Perm.takePayment), Grant.deny);
    });

    test('D without a delegation is denied; with it allowed', () {
      final r = authorize(
        actor: a('mgr'),
        device: pos,
        perm: Perm.manageStaff,
        tenantId: tenant,
      );
      expect(r.allowed, isFalse);
      expect(r.reason, 'delegation_required');
      expect(
        authorize(
          actor: a('mgr-staff'),
          device: pos,
          perm: Perm.manageStaff,
          tenantId: tenant,
        ).allowed,
        isTrue,
      );
    });

    test('cashier: settles payments, cannot touch staff or bank settings', () {
      bool can(Perm p) => authorize(
        actor: a('cash'),
        device: pos,
        perm: p,
        tenantId: tenant,
      ).allowed;
      expect(can(Perm.takePayment), isTrue);
      expect(can(Perm.manageStaff), isFalse);
      expect(can(Perm.paymentAccountSettings), isFalse);
    });

    test('kitchen device: kitchen prep only, no money, no orders', () {
      final k = device('k', DeviceRole.kitchen);
      for (final p in Perm.values) {
        final r = authorize(
          actor: a('owner'),
          device: k,
          perm: p,
          tenantId: tenant,
        );
        expect(r.allowed, p == Perm.kitchenPrep, reason: '$p');
      }
    });

    test('display device: no action at all', () {
      final tv = device('tv', DeviceRole.display);
      for (final p in Perm.values) {
        expect(
          authorize(
            actor: a('owner'),
            device: tv,
            perm: p,
            tenantId: tenant,
          ).allowed,
          isFalse,
          reason: '$p',
        );
      }
    });

    test('payment phone: submit payment events only, no staff access', () {
      final phone = device('pp', DeviceRole.paymentPhone);
      for (final p in Perm.values) {
        final r = authorize(
          actor: a('owner'),
          device: phone,
          perm: p,
          tenantId: tenant,
        );
        expect(r.allowed, p == Perm.submitPaymentEvent, reason: '$p');
      }
      // No staff role grants payment submission on a POS.
      expect(
        authorize(
          actor: a('owner'),
          device: pos,
          perm: Perm.submitPaymentEvent,
          tenantId: tenant,
        ).allowed,
        isFalse,
      );
    });

    test('other tenant and unknown actor are denied', () {
      expect(
        authorize(
          actor: a('alien'),
          device: pos,
          perm: Perm.createOrder,
          tenantId: tenant,
        ).reason,
        'actor_tenant_mismatch',
      );
      expect(
        authorize(
          actor: a('owner'),
          device: device('x', DeviceRole.pos, t: 'tenant-b'),
          perm: Perm.createOrder,
          tenantId: tenant,
        ).reason,
        'device_tenant_mismatch',
      );
      expect(
        authorize(
          actor: null,
          device: pos,
          perm: Perm.createOrder,
          tenantId: tenant,
        ).allowed,
        isFalse,
      );
    });

    test('own grant needs the resource owner to be the actor', () {
      bool served(String? owner) => authorize(
        actor: a('w1'),
        device: pos,
        perm: Perm.confirmServed,
        tenantId: tenant,
        resourceOwnerActorId: owner,
      ).allowed;
      expect(served('w1'), isTrue);
      expect(served('w2'), isFalse);
      expect(served(null), isFalse);
    });

    test('old actor JSON without delegations reads as none', () {
      final r = ActorRecord.fromJson({
        'id': 'x',
        'tenant_id': tenant,
        'roles': ['waiter'],
      });
      expect(r.delegations, isEmpty);
      final round = ActorRecord.fromJson(a('mgr-staff').toJson());
      expect(round.delegations, {Perm.manageStaff});
    });
  });

  group('hub enforcement', () {
    late Directory dir;
    late Hub hub;
    // Fresh records per hub: DeviceRecord.revoked is mutable.
    List<DeviceRecord> devices() => [
      device('pos1', DeviceRole.pos),
      device('pos2', DeviceRole.pos),
      device('kit', DeviceRole.kitchen),
      device('tv', DeviceRole.display),
      device('pay', DeviceRole.paymentPhone),
    ];

    /// Genesis events: one per device and staff member.
    final seeded = devices().length + actors.length;

    Hub openHub() => Hub.open(
      store: storeAt('${dir.path}/journal.jsonl'),
      hubId: 'hub-a',
      tenantId: tenant,
      branchId: branch,
      devices: devices(),
      actors: actors,
    )..recordBoot();

    DeviceRecord dev(String id) => hub.deviceForToken('token-$id')!;

    var n = 0;
    CommandEnvelope cmd(
      String type,
      String entity,
      int rev,
      Map<String, Object?> payload, {
      String device = 'pos1',
      String actor = 'owner',
      String? id,
    }) => CommandEnvelope(
      commandId: id ?? 'c${n++}',
      tenantId: tenant,
      branchId: branch,
      deviceId: device,
      actorUserId: actor,
      type: type,
      entityId: entity,
      expectedRevision: rev,
      issuedAtDevice: '2026-12-19T10:00:00Z',
      payload: payload,
    );

    CommandEnvelope submit(
      String order, {
      String device = 'pos1',
      String actor = 'w1',
      String? id,
    }) => cmd(
      'spike.order_submit',
      order,
      0,
      {
        'table': 'T1',
        'items': [
          {'name': 'Shiro', 'qty': 1},
        ],
        'total_santim': 70000,
      },
      device: device,
      actor: actor,
      id: id,
    );

    CommandEnvelope status(
      String order,
      String to,
      int rev, {
      String device = 'kit',
      String actor = 'chef',
      String? id,
    }) => cmd(
      'spike.order_status',
      order,
      rev,
      {'status': to},
      device: device,
      actor: actor,
      id: id,
    );

    CommandEnvelope setRoles(
      String target,
      List<String> roles, {
      List<String> delegations = const [],
      String actor = 'owner',
      int? rev,
      String? id,
    }) => cmd(
      'staff.set_roles',
      target,
      rev ?? hub.revisionOf(target),
      {'actor_id': target, 'roles': roles, 'delegations': delegations},
      actor: actor,
      id: id,
    );

    CommandStatus send(CommandEnvelope c) =>
        hub.handle(c, authDevice: dev(c.deviceId)).status;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('authz_test');
      hub = openHub();
    });

    tearDown(() async {
      await hub.close();
      dir.deleteSync(recursive: true);
    });

    test('unknown command is denied and audited (default deny)', () {
      final r = hub.handle(
        cmd('menu.drop_table', 'x', 0, {}),
        authDevice: dev('pos1'),
      );
      expect(r.status, CommandStatus.forbidden);
      expect(hub.auditLog.single.action, 'menu.drop_table');
      expect(hub.auditLog.single.perm, isNull);
      expect(hub.seq, seeded, reason: 'only genesis events');
    });

    test('unknown status (no perm mapped) is denied', () {
      expect(send(submit('o1')), CommandStatus.ok);
      expect(
        send(status('o1', 'teleported', 1, device: 'pos1', actor: 'owner')),
        CommandStatus.forbidden,
      );
    });

    test('waiter creates own order but cannot set kitchen statuses', () {
      expect(send(submit('o1')), CommandStatus.ok);
      for (final to in ['accepted', 'preparing', 'ready', 'rejected']) {
        expect(
          send(status('o1', to, 1, device: 'pos1', actor: 'w1')),
          CommandStatus.forbidden,
          reason: to,
        );
      }
      expect(send(status('o1', 'accepted', 1)), CommandStatus.ok);
    });

    test('waiter can mark own order served, not another waiter\'s', () {
      expect(send(submit('o1', actor: 'w1')), CommandStatus.ok);
      expect(send(status('o1', 'accepted', 1)), CommandStatus.ok);
      expect(send(status('o1', 'ready', 2)), CommandStatus.ok);
      expect(
        send(status('o1', 'served', 3, device: 'pos2', actor: 'w2')),
        CommandStatus.forbidden,
      );
      expect(hub.auditLog.last.reason, 'not_own_record');
      expect(
        send(status('o1', 'served', 3, device: 'pos1', actor: 'w1')),
        CommandStatus.ok,
      );
      // Returning (refund/void) is not a waiter action, even on own order.
      expect(
        send(status('o1', 'returned', 4, device: 'pos1', actor: 'w1')),
        CommandStatus.forbidden,
      );
    });

    test('kitchen device cannot submit an order or touch money', () {
      expect(
        send(submit('o1', device: 'kit', actor: 'chef')),
        CommandStatus.forbidden,
      );
      // Even an owner signed in on the kitchen device.
      expect(
        send(submit('o2', device: 'kit', actor: 'owner')),
        CommandStatus.forbidden,
      );
      expect(send(submit('o3')), CommandStatus.ok);
      expect(send(status('o3', 'accepted', 1)), CommandStatus.ok);
      expect(send(status('o3', 'ready', 2)), CommandStatus.ok);
      expect(
        send(status('o3', 'returned', 3, device: 'kit', actor: 'owner')),
        CommandStatus.forbidden,
      );
    });

    test('display device can send no commands', () {
      expect(
        send(submit('o1', device: 'tv', actor: 'owner')),
        CommandStatus.forbidden,
      );
      expect(send(submit('o2')), CommandStatus.ok);
      expect(
        send(status('o2', 'accepted', 1, device: 'tv', actor: 'chef')),
        CommandStatus.forbidden,
      );
    });

    test('payment phone device cannot create orders', () {
      expect(
        send(submit('o1', device: 'pay', actor: 'owner')),
        CommandStatus.forbidden,
      );
      expect(hub.auditLog.last.reason, 'device_role_paymentPhone_ceiling');
    });

    test('cashier cannot change roles', () {
      expect(
        send(setRoles('w1', ['waiter'], actor: 'cash')),
        CommandStatus.forbidden,
      );
      expect(hub.auditLog.last.reason, 'role_not_allowed');
    });

    test('manager: D without delegation denied, with delegation allowed', () {
      expect(
        send(setRoles('w1', ['waiter', 'manager'], actor: 'mgr')),
        CommandStatus.forbidden,
      );
      expect(hub.auditLog.last.reason, 'delegation_required');
      expect(
        send(setRoles('w1', ['waiter', 'manager'], actor: 'mgr-staff')),
        CommandStatus.ok,
      );
      expect(hub.actor('w1')!.roles, {StaffRole.waiter, StaffRole.manager});
    });

    test('nobody changes their own roles', () {
      expect(
        send(setRoles('owner', ['owner', 'waiter'], actor: 'owner')),
        CommandStatus.forbidden,
      );
      expect(hub.auditLog.last.reason, 'self_role_change');
    });

    test('manager cannot grant owner or a delegation they lack', () {
      expect(
        send(setRoles('w1', ['owner'], actor: 'mgr-staff')),
        CommandStatus.forbidden,
      );
      expect(hub.auditLog.last.reason, 'only_owner_grants_owner');
      expect(
        send(
          setRoles(
            'w1',
            ['waiter'],
            delegations: ['pairRevokeDevices'],
            actor: 'mgr-staff',
          ),
        ),
        CommandStatus.forbidden,
      );
      expect(hub.auditLog.last.reason, 'delegation_above_ceiling');
      // A role the manager does not hold (cashier).
      expect(
        send(setRoles('w1', ['cashier'], actor: 'mgr-staff')),
        CommandStatus.forbidden,
      );
      // The owner sits above every role and may grant one it does not hold.
      expect(
        send(setRoles('w1', ['waiter', 'cashier'], actor: 'owner')),
        CommandStatus.ok,
      );
      // Nor change an owner.
      expect(
        send(setRoles('mgr', ['manager'], actor: 'mgr-staff')),
        CommandStatus.ok,
      );
      expect(
        send(setRoles('owner', ['manager'], actor: 'mgr-staff')),
        CommandStatus.forbidden,
      );
      expect(hub.auditLog.last.reason, 'only_owner_changes_owner');
      expect(hub.actor('owner')!.roles, {StaffRole.owner});
    });

    test('actor from another tenant is denied', () {
      expect(send(submit('o1', actor: 'alien')), CommandStatus.forbidden);
      expect(hub.auditLog.last.reason, 'actor_tenant_mismatch');
    });

    test('revoked device retrying the same command_id gets deviceRevoked', () {
      final c = submit('o1', id: 'same');
      expect(send(c), CommandStatus.ok);
      expect(send(c), CommandStatus.duplicate);
      expect(
        send(
          cmd('device.revoke', 'pos1', hub.revisionOf('pos1'), {
            'device_id': 'pos1',
          }, device: 'pos2'),
        ),
        CommandStatus.ok,
      );
      final r = hub.handle(c, authDevice: dev('pos1'));
      expect(r.status, CommandStatus.deviceRevoked);
      expect(r.seq, isNull);
      expect(hub.auditLog.last.outcome, 'deviceRevoked');
    });

    test('actor whose roles were removed cannot replay a stored reply', () {
      final c = submit('o1', actor: 'w1', id: 'same');
      expect(send(c), CommandStatus.ok);
      expect(send(setRoles('w1', [])), CommandStatus.ok);
      final r = hub.handle(c, authDevice: dev('pos1'));
      expect(r.status, CommandStatus.forbidden);
      expect(r.seq, isNull);
    });

    test('role changes are journaled and replayed', () async {
      expect(
        send(setRoles('cash', ['cashier'], delegations: ['createOrder'])),
        CommandStatus.ok,
      );
      expect(send(submit('o1', actor: 'cash')), CommandStatus.ok);
      await hub.close();
      hub = openHub();
      expect(hub.actor('cash')!.delegations, {Perm.createOrder});
      expect(send(submit('o2', actor: 'cash')), CommandStatus.ok);
    });

    test(
      'denials survive a reopen as audit records without moving seq',
      () async {
        expect(send(submit('o1')), CommandStatus.ok);
        expect(send(submit('o2', actor: 'chef')), CommandStatus.forbidden);
        expect(
          send(submit('o3', device: 'tv', actor: 'owner')),
          CommandStatus.forbidden,
        );
        final before = hub.auditLog;
        expect(before, hasLength(2));
        expect(hub.seq, seeded + 1);
        await hub.close();
        hub = openHub();
        expect(hub.seq, seeded + 1);
        expect(hub.stats()['committed_commands'], 1);
        final after = hub.auditLog;
        expect(after, hasLength(2));
        expect(after.first.toJson(), before.first.toJson());
        expect(after.first.actorId, 'chef');
        expect(after.first.deviceId, 'pos1');
        expect(after.first.action, 'spike.order_submit');
        expect(after.first.perm, 'createOrder');
        expect(after.first.outcome, 'forbidden');
        // Next commit continues the same sequence.
        expect(
          hub.handle(submit('o4'), authDevice: dev('pos1')).seq,
          seeded + 2,
        );
        // Read-only view.
        expect(() => after.add(after.first), throwsUnsupportedError);
      },
    );

    test(
      'audit records hold no payload values',
      skip: useSqlite ? 'journal file only; SQLite: sqlite_store_test' : null,
      () {
        send(submit('o1', actor: 'chef'));
        final line = File('${dir.path}/journal.jsonl')
            .readAsLinesSync()
            .firstWhere((l) => l.contains('"k":"audit"'));
        expect(line, isNot(contains('70000')));
        expect(line, isNot(contains('Shiro')));
        expect(line, isNot(contains('token')));
      },
    );
  });

  group('event scoping', () {
    HubEvent ev(String type, Map<String, Object?> data) => HubEvent(
      writerGeneration: 1,
      seq: 1,
      type: type,
      entityId: 'o1',
      revision: 1,
      data: data,
      committedAt: 'x',
    );
    final submitted = ev('order.submitted', {
      'status': 'submitted',
      'table': 'T4',
      'items': ['Shiro'],
      'total_santim': 70000,
      'actor': 'w1',
    });
    ActorRecord a(String id) => actors.firstWhere((x) => x.id == id);

    test('kitchen and display never see money fields', () {
      for (final role in [DeviceRole.kitchen, DeviceRole.display]) {
        final e = scopeEventFor(submitted, deviceRole: role)!;
        expect(e.data.keys.where((k) => k.endsWith('_santim')), isEmpty);
        expect(e.data['items'], ['Shiro']);
        expect(
          scopeEventFor(
            ev('device.revoked', {'device_id': 'd'}),
            deviceRole: role,
          ),
          isNull,
        );
      }
    });

    test('payment phone sees no events', () {
      expect(
        scopeEventFor(submitted, deviceRole: DeviceRole.paymentPhone),
        isNull,
      );
    });

    test('waiter sees own order in full, others as occupancy only', () {
      final own = scopeEventFor(
        submitted,
        deviceRole: DeviceRole.pos,
        viewer: a('w1'),
      )!;
      expect(own.data, submitted.data);
      final other = scopeEventFor(
        submitted,
        deviceRole: DeviceRole.pos,
        viewer: a('w2'),
      )!;
      expect(other.data, {'status': 'submitted', 'table': 'T4'});
      expect(other.entityId, 'o1');
      // A status event on w1's order, changed by the chef.
      final st = ev('order.status', {'status': 'ready', 'actor': 'chef'});
      expect(
        scopeEventFor(
          st,
          deviceRole: DeviceRole.pos,
          viewer: a('w2'),
          orderOwnerActorId: 'w1',
        )!.data,
        {'status': 'ready'},
      );
      expect(
        scopeEventFor(
          st,
          deviceRole: DeviceRole.pos,
          viewer: a('w1'),
          orderOwnerActorId: 'w1',
        )!.data,
        st.data,
      );
    });

    test('cashier sees sessions in full; kitchen staff on POS see none', () {
      expect(
        scopeEventFor(
          submitted,
          deviceRole: DeviceRole.pos,
          viewer: a('cash'),
        )!.data,
        submitted.data,
      );
      expect(
        scopeEventFor(submitted, deviceRole: DeviceRole.pos, viewer: a('chef')),
        isNull,
      );
    });

    test('staff and device events only for those who manage them', () {
      final roles = ev('staff.roles_set', {'actor_id': 'w1'});
      expect(
        scopeEventFor(roles, deviceRole: DeviceRole.pos, viewer: a('w2')),
        isNull,
      );
      expect(
        scopeEventFor(roles, deviceRole: DeviceRole.pos, viewer: a('owner')),
        isNotNull,
      );
      expect(
        scopeEventFor(roles, deviceRole: DeviceRole.pos, viewer: a('mgr')),
        isNull,
      );
    });

    test('device-only POS stream (no staff session yet) is unchanged', () {
      expect(
        scopeEventFor(submitted, deviceRole: DeviceRole.pos),
        same(submitted),
      );
    });
  });
}
