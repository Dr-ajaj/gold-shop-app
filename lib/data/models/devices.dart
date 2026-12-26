import 'package:gold_core/gold_core.dart' show tx, tr;

import 'common.dart';

/// «حماية الأجهزة» (v157, 2026-12-24): devices of a shop as its owner sees them.
enum DeviceStatus {
  pending,
  approved,
  blocked;

  static DeviceStatus of(Object? v) => values.firstWhere((s) => s.name == v, orElse: () => pending);
}

class ShopDevice {
  const ShopDevice({required this.id, required this.person, required this.label, this.isOwner = false, this.status = DeviceStatus.pending, this.byDeveloper = false, this.current = false, this.lastSeen});

  factory ShopDevice.fromJson(Map<String, Object?> j) {
    final label = ((j['label'] as String?) ?? '').trim();
    final platform = switch (j['platform']) {
      'web' => tr('متصفح'),
      'android' => tr('أندرويد'),
      'ios' => tr('آيفون'),
      'windows' => tr('ويندوز'),
      'macos' => tr('ماك'),
      _ => tr('جهاز'),
    };
    return ShopDevice(
      id: j['id'] as String,
      person: ((j['email'] as String?) ?? '').split('@').first,
      label: label.isEmpty ? platform : '$platform · $label',
      isOwner: j['role'] == 'owner',
      status: DeviceStatus.of(j['status']),
      byDeveloper: j['by_developer'] == true,
      current: j['current'] == true,
      lastSeen: dtOrNull(j['last_seen']),
    );
  }

  /// The approval's id, never the device's own secret id.
  final String id;
  final String person, label;
  final bool isOwner;
  final DeviceStatus status;

  /// Blocked by the developer: the owner can't change it.
  final bool byDeveloper;

  /// The device this list is open on.
  final bool current;
  final DateTime? lastSeen;

  ShopDevice withStatus(DeviceStatus s, {bool byDeveloper = false}) =>
      ShopDevice(id: id, person: person, label: label, isOwner: isOwner, status: s, byDeveloper: byDeveloper, current: current, lastSeen: lastSeen);
}

/// An employee and whether the account is shut on every device.
class StaffLock {
  const StaffLock({required this.memberId, required this.person, this.locked = false, this.byDeveloper = false});
  final String memberId, person;
  final bool locked, byDeveloper;
}

class ShopDevices {
  const ShopDevices({this.enabled = false, this.ownerLimit, this.staffLimit, this.shopLimit, this.devices = const [], this.staff = const []});

  factory ShopDevices.fromJson(Map<String, Object?> j) {
    int? n(String k) => (j[k] as num?)?.toInt();
    List<Map<String, Object?>> l(String k) => [for (final x in (j[k] as List?) ?? const []) (x as Map).cast<String, Object?>()];
    return ShopDevices(
      enabled: j['enabled'] == true,
      ownerLimit: n('owner_limit'),
      staffLimit: n('staff_limit'),
      shopLimit: n('shop_limit'),
      devices: [for (final d in l('devices')) ShopDevice.fromJson(d)],
      staff: [
        for (final s in l('staff'))
          StaffLock(memberId: s['member_id'] as String, person: ((s['email'] as String?) ?? '').split('@').first, locked: s['locked'] == true || s['by_developer'] == true, byDeveloper: s['by_developer'] == true),
      ],
    );
  }

  /// The developer switched the protection on for this shop.
  final bool enabled;

  /// Approved devices allowed per owner / per employee / in the shop (null = no limit).
  final int? ownerLimit, staffLimit, shopLimit;
  final List<ShopDevice> devices;
  final List<StaffLock> staff;

  List<ShopDevice> get waiting => [for (final d in devices) if (d.status == DeviceStatus.pending) d];
  int get approvedCount => devices.where((d) => d.status == DeviceStatus.approved).length;
}

/// The server's refusals in the app's words.
DataException deviceError(String message) => switch (message) {
  _ when message.contains('device_limit_person') => DataException('device_limit', tx('وصل لحد أجهزته — احظر جهازه القديم أول', 'بلغ حد أجهزته — احظر جهازه القديم أولاً')),
  _ when message.contains('device_limit_shop') => DataException('device_limit', tx('وصلت لحد أجهزة المحل', 'بلغت حد أجهزة المحل')),
  _ when message.contains('this device') => DataException('device_self', tx('هذا الجهاز الذي تستخدمه', 'هذا هو الجهاز الذي تستخدمه')),
  _ when message.contains('decided by the developer') => DataException('device_dev', tx('هذا قرار المطوّر — تواصل معه', 'هذا قرار المطوّر — تواصل معه')),
  _ => DataException.permission,
};
