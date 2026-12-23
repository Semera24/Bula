// Manual check of a real hub phone (stage 4): this laptop acts as a staff
// phone. Skipped unless BULA_PROBE_CODE is set.
//
// 1. Install a test build on the phone:
//      flutter build apk --release --dart-define=BULA_DEMO=false
//          --dart-define=BULA_HUB_LOOPBACK=true
//    (loopback: the hub listens on the phone itself only, so testing on a
//    public Wi-Fi opens no port there.)
// 2. On the phone: start the café, finish setup, add a waiter; note the
//    code.
// 3. adb forward tcp:8443 tcp:8443
// 4. $env:BULA_PROBE_CODE = '<code>'; flutter test tool/phone_hub_probe_test.dart
//
// Made-up data only. The probe's own files go to a temp folder and are
// deleted afterwards.
import 'dart:io';

import 'package:bula_prototype/app/hub_boot.dart';
import 'package:bula_prototype/domain/models.dart';
import 'package:bula_prototype/hub/hub_boot_io.dart';
import 'package:bula_prototype/hub/hub_store.dart';
import 'package:bula_prototype/hub/remote_port.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> until(bool Function() f, String what) async {
  for (var i = 0; i < 500; i++) {
    if (f()) return;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  fail('timed out waiting for $what');
}

void main() {
  final code = Platform.environment['BULA_PROBE_CODE'] ?? '';
  final address = Platform.environment['BULA_PROBE_ADDRESS'] ?? '127.0.0.1';

  test(
    'a staff phone joins the real hub phone, reads it and sends an '
    'order',
    () async {
      final dir = Directory.systemTemp.createTempSync('bula_phone_probe');
      String? who;
      HubRestaurantStore? staff;
      try {
        final HubOpened o;
        try {
          o = await IoHubBoot(
            () async => dir.path,
            pinRounds: 1000,
            phoneLabel: 'Laptop probe',
          ).join(address: address, code: code, pin: '1357', actor: () => who);
        } on JoinFailed catch (e) {
          fail('join refused: ${e.key}');
        }
        who = o.personId;
        staff = o.repo as HubRestaurantStore;
        await until(() => staff!.connection == HubConnection.live, 'live');
        await until(() => staff!.tables.isNotEmpty, 'tables');
        final me = staff.staffById(o.personId)!;
        // ignore: avoid_print
        print(
          'joined as ${me.name.en} (${me.role.name}); café '
          '"${staff.restaurantName}"; ${staff.staff.length} staff, '
          '${staff.tables.length} tables, ${staff.menu.length} menu items',
        );
        final table = staff.tables.first;
        final item = staff.menu.firstWhere((m) => m.available);
        staff.submitOrder(
          tableId: table.id,
          waiterId: o.personId,
          lines: [OrderLine(item, 1)],
        );
        await (staff.port as RemoteHubPort).settled();
        expect(staff.refusals, isEmpty, reason: '${staff.refusals}');
        // ignore: avoid_print
        print('order sent: 1 × ${item.name.en} at ${table.label}');
      } finally {
        await staff?.close();
        try {
          dir.deleteSync(recursive: true);
        } on FileSystemException {
          // cleaned by the system
        }
      }
    },
    skip: code.isEmpty
        ? 'set BULA_PROBE_CODE (see the top of this file)'
        : false,
  );
}
