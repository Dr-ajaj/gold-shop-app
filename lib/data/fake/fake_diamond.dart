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

  /// What the last seasons sold (bought before each, so the stock stays), and
  /// the rent and wages of the last months.
  void _seedSeasons(String today) {
    const names = ['طقم', 'خاتم', 'أسورة', 'سلسلة', 'طقم', 'عقد', 'حلق', 'سبيكة 10 جرامات', 'خاتم', 'أسورة'];
    var i = 0;
    for (final season in Season.values) {
      final when = seasonTurns(season, today).last;
      if (when == null) continue;
      final from = DateTime.parse('${when.from}T00:00:00Z'), bought = <int, double>{};
      for (var d = -20; d < when.length; d++) {
        final date = isoDate(from.add(Duration(days: d)));
        final n = d < 0 ? 2 : (season == Season.adha ? 3 : 4) + d % 2;
        for (var k = 0; k < n; k++, i++) {
          final bar = names[i % names.length].startsWith('سبيكة');
          final karat = bar ? 24 : const [21, 21, 18, 21][i % 4];
          final w = bar ? 10.0 : 3.0 + (i * 29 % 110) / 10, price = karat == 24 ? 122.0 : (karat == 18 ? 92.0 : 107.0);
          final received = (w * (price + 7)).roundToDouble();
          b.salesT['z$i'] = Sale(id: 'z$i', date: date, karat: karat, price: price, weight: w, receivedUsd: received, note: names[i % names.length], payments: [PaymentLine(method: PayMethod.mada, currency: Currency.sar, amount: received * 3.75, perUsd: 3.75)], rate: 154.75, createdAt: from.add(Duration(days: d, hours: 9)), createdBy: 'u-owner');
          bought[karat] = (bought[karat] ?? 0) + w;
        }
      }
      for (final e in bought.entries) {
        final w = (e.value * 100).round() / 100, price = e.key == 24 ? 120.0 : (e.key == 18 ? 90.0 : 105.0);
        final id = 'z-${season.name}-${e.key}';
        b.purchasesT[id] = Purchase(id: id, date: isoDate(from.subtract(const Duration(days: 30))), karat: e.key, price: price, weight: w, total: price * w, createdAt: from.subtract(const Duration(days: 30)));
      }
    }
    for (var m = 1; m <= 3; m++) {
      final now = DateTime.parse('${today}T00:00:00Z'), ym = isoDate(DateTime.utc(now.year, now.month - m)).substring(0, 7);
      for (final (k, (kind, usd)) in const [('إيجار', 1600.0), ('رواتب', 2400.0), ('كهرباء', 160.0)].indexed) {
        b.expensesT['zx$m$k'] = Expense(id: 'zx$m$k', date: '$ym-0${k + 1}', category: kind, amountUsd: usd, createdAt: DateTime.parse('$ym-0${k + 1}T09:00:00Z'));
      }
    }
    for (final s in b.salesT.values.where((s) => s.id.startsWith('x')).toList()) {
      final received = (s.weight * (s.price + 9)).roundToDouble();
      b.salesT[s.id] = s.copyWith(receivedUsd: received, payments: [for (final p in s.payments) PaymentLine(method: p.method, currency: p.currency, amount: received * (p.perUsd ?? 1), perUsd: p.perUsd)]);
    }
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
    // One of the shop's own (v196).
    final own = today.add(const Duration(days: 12));
    occasionsT['o9'] = Occasion(id: 'o9', customerId: '', name: 'ذكرى افتتاح المحل', kind: OccasionKind.other, month: own.month, day: own.day, createdAt: now);
    _seedSeasons(isoDate(today));
    final gold = FakeBackend.demoGold;
    targetsT['t0'] = PriceTarget(id: 't0', karat: 21, down: true, usd: gold[21]!.usdSell * .97, createdAt: now.subtract(const Duration(days: 2)));
    targetsT['t1'] = PriceTarget(id: 't1', karat: 24, down: false, usd: gold[24]!.usdSell * 1.05, createdAt: now.subtract(const Duration(days: 5)));
    linksT['s0'] = ShowLink(id: 's0', kind: ShowKind.tv, token: 'K7M2QX', pieces: const ['piece9', 'piece12', 'piece1', 'piece3'], createdAt: now);
    linksT['s1'] = ShowLink(id: 's1', kind: ShowKind.album, token: 'R4T9WB', customerId: 'd1', pieces: const ['piece12', 'piece9', 'piece3', 'piece7', 'piece11'], createdAt: now.subtract(const Duration(days: 1)));
    linksT['s2'] = ShowLink(id: 's2', kind: ShowKind.album, token: 'H3N8VC', customerId: 'c1', pieces: const ['piece1', 'piece2'], createdAt: now.subtract(const Duration(days: 6)));
    linksT['s3'] = ShowLink(id: 's3', kind: ShowKind.prices, token: 'P5W8NA', createdAt: now);
    const ages = [212, 14, 121, 8, 35, 96, 41, 158, 3, 67, 103, 184, 22];
    for (final (i, e) in b.pieces.piecesT.entries.toList().indexed) {
      b.pieces.piecesT[e.key] = e.value.copyWith(createdAt: now.subtract(Duration(days: ages[i % ages.length])));
    }
  }
}
