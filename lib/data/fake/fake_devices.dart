import '../contracts.dart';

/// Demo of «حماية الأجهزة» with the server's rules. The limits are examples.
class FakeDevices implements DevicesService {
  FakeDevices({this.enabled = false});

  final bool enabled;
  final int ownerLimit = 3, staffLimit = 1, shopLimit = 5;

  /// How many times «تسجيل الخروج من كل الأجهزة» ran (tests).
  int signOuts = 0;

  List<ShopDevice> _devices = [
    ShopDevice(id: '1', person: 'أبو أحمد', label: 'iPhone', isOwner: true, status: DeviceStatus.approved, current: true, lastSeen: DateTime.now()),
    ShopDevice(id: '2', person: 'سالم', label: 'Samsung A54', status: DeviceStatus.approved, lastSeen: DateTime.now().subtract(const Duration(hours: 2))),
    const ShopDevice(id: '3', person: 'سالم', label: 'Chrome · Windows'),
    const ShopDevice(id: '4', person: 'ماجد', label: 'Safari · iPhone'),
  ];
  final _locked = <String>{};

  @override
  Future<ShopDevices> load() async => ShopDevices(
    enabled: enabled,
    ownerLimit: ownerLimit,
    staffLimit: staffLimit,
    shopLimit: shopLimit,
    devices: _devices,
    staff: [for (final p in {for (final d in _devices) if (!d.isOwner) d.person}) StaffLock(memberId: p, person: p, locked: _locked.contains(p))],
  );

  @override
  Future<ShopDevices> decide(String id, {required bool approve}) async {
    final d = _devices.firstWhere((x) => x.id == id);
    if (d.byDeveloper) throw deviceError('decided by the developer');
    if (!approve && d.current) throw deviceError('this device');
    if (approve && d.status != DeviceStatus.approved) {
      final mine = _devices.where((x) => x.person == d.person && x.status == DeviceStatus.approved).length;
      if (mine >= (d.isOwner ? ownerLimit : staffLimit)) throw deviceError('device_limit_person');
      if (_devices.where((x) => x.status == DeviceStatus.approved).length >= shopLimit) throw deviceError('device_limit_shop');
    }
    _devices = [for (final x in _devices) x.id == id ? x.withStatus(approve ? DeviceStatus.approved : DeviceStatus.blocked) : x];
    return load();
  }

  @override
  Future<ShopDevices> lockMember(String memberId, {required bool locked}) async {
    locked ? _locked.add(memberId) : _locked.remove(memberId);
    return load();
  }

  @override
  Future<ShopDevices> signOutOthers() async {
    signOuts++;
    return load();
  }
}
