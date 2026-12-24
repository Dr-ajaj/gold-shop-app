/// «الأجهزة» (2026-12-24), demo stage: a new phone or browser does nothing
/// until approved, each person and shop has a device limit, and a person can
/// be locked on every device. Pure rules + an in-memory sample; no server.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

enum DeviceStatus { pending, approved, blocked }

/// Who acts: the developer outranks the owner.
enum Actor { owner, developer }

enum ApproveError { personFull, shopFull, developerLock }

class ShopDevice {
  const ShopDevice({required this.id, required this.person, required this.label, this.isOwner = false, this.status = DeviceStatus.pending, this.blockedByDeveloper = false});
  final String id, person, label;
  final bool isOwner, blockedByDeveloper;
  final DeviceStatus status;

  ShopDevice withStatus(DeviceStatus s, {bool byDeveloper = false}) => ShopDevice(id: id, person: person, label: label, isOwner: isOwner, status: s, blockedByDeveloper: byDeveloper);
}

class DeviceAccess {
  const DeviceAccess({required this.devices, this.ownerLimit, this.staffLimit, this.shopLimit, this.locked = const {}});
  final List<ShopDevice> devices;

  /// Approved devices allowed per owner / per employee / in the shop (null = no limit).
  final int? ownerLimit, staffLimit, shopLimit;

  /// Locked people (name → locked by the developer).
  final Map<String, bool> locked;

  int get approvedCount => devices.where((d) => d.status == DeviceStatus.approved).length;

  /// Whether this device may open the shop.
  bool canOpen(ShopDevice d) => d.status == DeviceStatus.approved && !locked.containsKey(d.person);

  /// The owner never undoes a developer lock.
  bool _held(ShopDevice d, Actor by) => by == Actor.owner && (d.blockedByDeveloper || (locked[d.person] ?? false));

  ApproveError? approveError(String id, Actor by) {
    final d = devices.firstWhere((x) => x.id == id);
    if (d.status == DeviceStatus.approved) return null;
    if (_held(d, by)) return ApproveError.developerLock;
    final limit = d.isOwner ? ownerLimit : staffLimit;
    final mine = devices.where((x) => x.person == d.person && x.status == DeviceStatus.approved).length;
    if (limit != null && mine >= limit) return ApproveError.personFull;
    if (shopLimit != null && approvedCount >= shopLimit!) return ApproveError.shopFull;
    return null;
  }

  DeviceAccess approve(String id, Actor by) => approveError(id, by) != null ? this : _map(id, (d) => d.withStatus(DeviceStatus.approved));

  DeviceAccess block(String id, Actor by) {
    final d = devices.firstWhere((x) => x.id == id);
    if (_held(d, by)) return this;
    return _map(id, (d) => d.withStatus(DeviceStatus.blocked, byDeveloper: by == Actor.developer));
  }

  /// Locks or unlocks [person] on every device. The owner can't lock an owner.
  DeviceAccess setLocked(String person, bool on, Actor by) {
    if (by == Actor.owner && ((locked[person] ?? false) || devices.any((d) => d.person == person && d.isOwner))) return this;
    final next = {...locked};
    on ? next[person] = by == Actor.developer : next.remove(person);
    return _with(locked: next);
  }

  DeviceAccess _map(String id, ShopDevice Function(ShopDevice) f) => _with(devices: [for (final d in devices) d.id == id ? f(d) : d]);

  DeviceAccess _with({List<ShopDevice>? devices, Map<String, bool>? locked}) =>
      DeviceAccess(devices: devices ?? this.devices, ownerLimit: ownerLimit, staffLimit: staffLimit, shopLimit: shopLimit, locked: locked ?? this.locked);
}

/// Sample for the demo. The limits are examples, not decided plan numbers.
const demoDeviceAccess = DeviceAccess(
  ownerLimit: 3,
  staffLimit: 1,
  shopLimit: 5,
  devices: [
    ShopDevice(id: '1', person: 'أبو أحمد', label: 'iPhone', isOwner: true, status: DeviceStatus.approved),
    ShopDevice(id: '2', person: 'سالم', label: 'Samsung A54', status: DeviceStatus.approved),
    ShopDevice(id: '3', person: 'سالم', label: 'Chrome · Windows'),
    ShopDevice(id: '4', person: 'ماجد', label: 'Safari · iPhone'),
  ],
);

class DeviceAccessNotifier extends Notifier<DeviceAccess> {
  @override
  DeviceAccess build() => demoDeviceAccess;

  void set(DeviceAccess v) => state = v;
}

final deviceAccessProvider = NotifierProvider<DeviceAccessNotifier, DeviceAccess>(DeviceAccessNotifier.new);
