import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart';
import 'package:gold_shop_app/features/devices/device_access.dart';

void main() {
  const a = demoDeviceAccess;

  test('a new device opens nothing until approved', () {
    expect(a.canOpen(a.devices[3]), isFalse);
    final b = a.approve('4', Actor.owner);
    expect(b.canOpen(b.devices[3]), isTrue);
  });

  test('person and shop limits', () {
    expect(a.approveError('3', Actor.owner), ApproveError.personFull);
    final b = a.block('2', Actor.owner).approve('3', Actor.owner);
    expect(b.devices[2].status, DeviceStatus.approved);
    const full = DeviceAccess(
      shopLimit: 0,
      devices: [ShopDevice(id: 'x', person: 'p', label: 'l')],
    );
    expect(full.approveError('x', Actor.owner), ApproveError.shopFull);
  });

  test('a locked account is shut on every device', () {
    final b = a.setLocked('سالم', true, Actor.owner);
    expect(b.canOpen(b.devices[1]), isFalse);
  });

  test('the owner cannot undo a developer lock or block', () {
    final locked = a.setLocked('سالم', true, Actor.developer);
    expect(locked.setLocked('سالم', false, Actor.owner).locked, contains('سالم'));
    expect(locked.setLocked('سالم', true, Actor.owner).locked['سالم'], isTrue);
    final blocked = a.block('2', Actor.developer);
    expect(blocked.approveError('2', Actor.owner), ApproveError.developerLock);
    expect(blocked.block('2', Actor.owner).devices[1].blockedByDeveloper, isTrue);
  });

  test('the owner cannot lock an owner', () {
    expect(a.setLocked('أبو أحمد', true, Actor.owner).locked, isEmpty);
  });

  test('read-only view refuses every write until lifted', () {
    final lock = WriteLock(store: MemoryStore(), clock: const SystemClock(), currentBuild: 1);
    lock.setViewOnly(true);
    expect(lock.reason, WriteLockReason.offline);
    expect(lock.refusal(), isNotNull);
    lock.setViewOnly(false);
    expect(lock.refusal(), isNull);
  });
}
