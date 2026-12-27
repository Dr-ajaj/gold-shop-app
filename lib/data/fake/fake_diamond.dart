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

  /// The owner's own, as on the server (v185).
  bool get _allowed => b.role == Role.owner;

  @override
  Stream<List<Occasion>> watchOccasions() => b.hub.watch(() => _allowed ? [for (final o in occasionsT.values) if (b.customersT.containsKey(o.customerId)) o] : const []);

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
    linksT[l.id] = ShowLink(id: l.id, album: l.album, token: l.token, customerId: l.customerId, pieces: l.pieces, seconds: l.seconds, createdAt: l.createdAt ?? b.clock.now());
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

  /// The sample account: more customers with purchases, their days, prices
  /// waited for, and pieces of different ages.
  void seed() {
    final now = b.clock.now(), today = DateTime.utc(now.year, now.month, now.day);
    const names = [('أبو سلطان', '0503214567'), ('أم ريان', '0541239876'), ('أبو تركي', '0567894321'), ('نورة السالم', '0536547890')];
    for (final (i, (name, phone)) in names.indexed) {
      b.customersT['d$i'] = Customer(id: 'd$i', name: name, phone: phone, createdAt: now.subtract(Duration(days: 40 + i)));
    }
    for (final (i, s) in b.salesT.values.where((s) => s.customerId == null && s.id.startsWith('x')).toList().indexed) {
      if (i % 7 < 2) b.salesT[s.id] = s.copyWith(customerId: () => 'd${const [0, 0, 1, 0, 2, 1, 3][(i ~/ 7) % 7]}');
    }
    for (final (i, (who, kind, days)) in const [('d1', OccasionKind.birthday, 1), ('d0', OccasionKind.wedding, 6), ('c2', OccasionKind.newborn, 19), ('c1', OccasionKind.birthday, 48)].indexed) {
      final d = today.add(Duration(days: days));
      occasionsT['o$i'] = Occasion(id: 'o$i', customerId: who, kind: kind, month: d.month, day: d.day, createdAt: now);
    }
    final gold = FakeBackend.demoGold;
    targetsT['t0'] = PriceTarget(id: 't0', karat: 21, down: true, usd: gold[21]!.usdSell * .97, createdAt: now.subtract(const Duration(days: 2)));
    targetsT['t1'] = PriceTarget(id: 't1', karat: 24, down: false, usd: gold[24]!.usdSell * 1.05, createdAt: now.subtract(const Duration(days: 5)));
    linksT['s0'] = ShowLink(id: 's0', album: false, token: 'K7M2QX', pieces: const ['piece9', 'piece12', 'piece1', 'piece3'], createdAt: now);
    linksT['s1'] = ShowLink(id: 's1', album: true, token: 'R4T9WB', customerId: 'd1', pieces: const ['piece12', 'piece9', 'piece3', 'piece7', 'piece11'], createdAt: now.subtract(const Duration(days: 1)));
    linksT['s2'] = ShowLink(id: 's2', album: true, token: 'H3N8VC', customerId: 'c1', pieces: const ['piece1', 'piece2'], createdAt: now.subtract(const Duration(days: 6)));
    const ages = [212, 14, 121, 8, 35, 96, 41, 158, 3, 67, 103, 184, 22];
    for (final (i, e) in b.pieces.piecesT.entries.toList().indexed) {
      b.pieces.piecesT[e.key] = e.value.copyWith(createdAt: now.subtract(Duration(days: ages[i % ages.length])));
    }
  }
}
