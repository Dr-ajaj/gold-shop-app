import '../contracts.dart';
import 'fake_backend.dart';

/// Records of the diamond tools: in memory for the showcase account, the
/// offline cache of a real shop.
class FakeDiamond implements DiamondRepository {
  FakeDiamond(this.b);
  final FakeBackend b;
  final Map<String, Occasion> occasionsT = {};
  final Map<String, PriceTarget> targetsT = {};
  final Map<String, ShowLink> linksT = {};

  /// The owner's own, as on the server (v187).
  bool get _allowed => b.role == Role.owner;

  @override
  Stream<List<Occasion>> watchOccasions() => b.hub.watch(() => _allowed ? [for (final o in occasionsT.values) if (o.own || b.customersT.containsKey(o.customerId)) o] : const []);

  @override
  Future<void> saveOccasion(Occasion o) async {
    b.require((r) => r == Role.owner);
    occasionsT[o.id] = o;
    b.wrote('customer_occasions', 'upsert', o.toRow());
    b.changed();
  }

  @override
  Future<void> deleteOccasion(String id) async {
    b.require((r) => r == Role.owner);
    if (occasionsT.remove(id) == null) return;
    b.wrote('customer_occasions', 'delete', {'id': id});
    b.changed();
  }

  @override
  Stream<List<PriceTarget>> watchTargets() => b.hub.watch(() => _allowed ? targetsT.values.toList() : const []);

  @override
  Future<void> saveTarget(PriceTarget t) async {
    b.require((r) => r == Role.owner);
    targetsT[t.id] = PriceTarget(id: t.id, karat: t.karat, down: t.down, usd: t.usd, createdAt: t.createdAt ?? b.clock.now(), hitAt: t.hitAt);
    b.wrote('price_targets', 'upsert', t.toRow());
    b.changed();
  }

  @override
  Future<void> deleteTarget(String id) async {
    b.require((r) => r == Role.owner);
    if (targetsT.remove(id) == null) return;
    b.wrote('price_targets', 'delete', {'id': id});
    b.changed();
  }

  @override
  Stream<List<ShowLink>> watchLinks() => b.hub.watch(() => _allowed ? [for (final l in linksT.values) if (l.customerId == null || b.customersT.containsKey(l.customerId)) l] : const []);

  @override
  Future<void> saveLink(ShowLink l) async {
    b.require((r) => r == Role.owner);
    linksT[l.id] = ShowLink(id: l.id, kind: l.kind, token: l.token, customerId: l.customerId, pieces: l.pieces, seconds: l.seconds, dark: l.dark, design: l.design, createdAt: l.createdAt ?? b.clock.now());
    b.wrote('show_links', 'upsert', l.toRow());
    b.changed();
  }

  @override
  Future<void> deleteLink(String id) async {
    b.require((r) => r == Role.owner);
    if (linksT.remove(id) == null) return;
    b.wrote('show_links', 'delete', {'id': id});
    b.changed();
  }
}
