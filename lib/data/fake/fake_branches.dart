import '../contracts.dart';
import 'fake_backend.dart';

/// «الأفرع» of the showcase account (REFERENCE §44): which branch owns each
/// record, what the screen is showing, and goods moved between branches.
/// Demo only: real shops have no [BranchStore].
class BranchStore {
  BranchStore(this.b);
  final FakeBackend b;

  static const olaya = 'b1';
  static const malaz = 'b2';

  /// Branch id → name, the main branch first. A record whose branch is not
  /// known belongs to the main one.
  final Map<String, String> names = {};
  String get main => names.keys.first;

  /// More than one: only then the screens speak of branches.
  bool get several => names.length > 1;

  /// The branch this install belongs to.
  String? device;

  /// The branch picked on screen by someone who sees more than one; null = all.
  String? _picked;

  /// «المخزون»: show grams, piece count, or both.
  StockMode stockMode = StockMode.both;

  final Map<String, String> _of = {};

  /// Members who see every branch (the owner always does).
  final Set<String> allBranchMembers = {};

  /// Managers allowed to send / to confirm receipt (the owner always is).
  final Set<String> senders = {};
  final Set<String> receivers = {};

  Map<int, double> get openingSecond => openings[malaz] ?? const {};

  /// Opening grams by branch, all but the main one.
  final Map<String, Map<int, double>> openings = {};
  final List<Transfer> transfers = [];

  /// Difference found the last time a karat was weighed, by (branch, karat).
  final Map<(String, int), double> weighed = {};

  /// Changes of the opening grams, for the movement log.
  final List<Movement> openingEdits = [];
  int _rev = 0;

  Stream<int> watch() => b.hub.watch(() => ++_rev);

  Member? get _me {
    final u = b.auth.current.user;
    if (u == null) return null;
    return b.membersT.values.where((m) => m.userId == u.id || m.email.toLowerCase() == u.email.toLowerCase()).firstOrNull;
  }

  bool get isOwner => b.role == Role.owner;

  /// The one branch this user is tied to; null = sees every branch.
  String? get lockedTo {
    if (isOwner) return null;
    final m = _me;
    if (m != null && allBranchMembers.contains(m.id)) return null;
    return m == null ? device ?? main : of(m.id);
  }

  /// What the screens show; null = all branches.
  String? get view => lockedTo ?? _picked;

  /// Where a new record goes.
  String get writeBranch => view ?? device ?? main;

  void show(String? branch) {
    _picked = branch;
    b.changed();
  }

  String of(String id) => _of[id] ?? writeBranch;
  bool visible(String id) => view == null || of(id) == view;

  void assign(String id, String branch) => _of[id] = branch;

  /// Most branches the shop's package allows; null = no limit known.
  int? limit;

  void add(String name) {
    b.require((r) => r == Role.owner);
    final n = name.trim();
    if (n.isEmpty) throw DataException('invalid', tr('اكتب اسم الفرع'));
    if (names.isNotEmpty && limit != null && names.length >= limit!) throw DataException('limit', tr('باقتك تسمح بعدد {0} من الأفرع', [limit]));
    if (names.isEmpty) names[newId()] = tr('الفرع الرئيسي');
    names[newId()] = n;
    b.changed();
  }

  void rename(String id, String name) {
    b.require((r) => r == Role.owner);
    if (name.trim().isEmpty || !names.containsKey(id)) return;
    names[id] = name.trim();
    b.changed();
  }

  /// Gives every record that has no branch yet the current one.
  void claim() {
    final to = writeBranch;
    for (final ids in [b.salesT.keys, b.purchasesT.keys, b.customersT.keys, b.membersT.keys, b.pieces.piecesT.keys]) {
      for (final id in ids) {
        _of.putIfAbsent(id, () => to);
      }
    }
  }

  /// Splits the sample data over the two branches and adds their managers.
  void seed() {
    names.addAll(const {olaya: 'فرع العليا', malaz: 'فرع الملز'});
    device = olaya;
    openings[malaz] = {18: 150, 21: 400, 24: 100};
    var i = 0;
    for (final ids in [b.salesT.keys, b.purchasesT.keys, b.pieces.piecesT.keys]) {
      for (final id in ids) {
        // The last seasons' sales and their buys stay together.
        _of[id] = id.startsWith('z') ? olaya : (i++ % 3 == 2 ? malaz : olaya);
      }
    }
    i = 0;
    for (final id in b.customersT.keys) {
      _of[id] = (i++).isEven ? olaya : malaz;
    }
    for (final m in b.membersT.values) {
      _of[m.id] = m.role == Role.viewer || m.role == Role.owner ? olaya : malaz;
    }
    for (final (id, name, branch) in [('m-mgr1', 'أحمد', olaya), ('m-mgr2', 'سعد', malaz)]) {
      b.membersT[id] = Member(id: id, userId: branch == olaya ? 'u-manager' : null, email: branch == olaya ? 'manager@demo.local' : 'saad@demo.local', role: Role.manager, displayName: name, createdAt: b.clock.now());
      _of[id] = branch;
      receivers.add(id);
    }
    senders.add('m-mgr1');
  }

  Member? get _manager => b.role == Role.manager ? _me : null;

  /// Branches this user may send from.
  List<String> get sendFrom {
    if (isOwner) return names.keys.toList();
    final m = _manager;
    return m != null && senders.contains(m.id) ? [of(m.id)] : const [];
  }

  bool canReceive(String branch) {
    if (isOwner) return true;
    final m = _manager;
    return m != null && receivers.contains(m.id) && of(m.id) == branch;
  }

  bool get canTransfer => isOwner || sendFrom.isNotEmpty || names.keys.any(canReceive);

  /// Sent but not yet confirmed, for branches this user may confirm.
  List<Transfer> get incoming => [for (final t in transfers) if (!t.received && canReceive(t.to)) t];

  bool inTransit(String pieceId) => transfers.any((t) => !t.received && t.pieceIds.contains(pieceId));

  static int _cg(double g) => (g * 100).round();

  /// Name of a member by user id or email; the role when unknown.
  String who(String? userId, [String? email]) {
    final m = b.membersT.values.where((m) => (userId != null && m.userId == userId) || (email != null && m.email.toLowerCase() == email.toLowerCase())).firstOrNull;
    return m == null ? '' : (m.role == Role.owner ? m.role.labelAr : m.displayName);
  }

  String get _actor {
    final u = b.auth.current.user;
    final name = who(u?.id, u?.email);
    return name.isNotEmpty ? name : (b.role?.labelAr ?? '');
  }

  /// Keeps how far the weighed grams are from the book; null forgets it. The
  /// stock itself is not changed.
  void weigh(String branch, int karat, double? actual) {
    b.require((r) => r.canEditStock);
    if (actual == null) {
      weighed.remove((branch, karat));
    } else {
      weighed[(branch, karat)] = (_cg(actual) - _cg(stockOf(branch, karat))) / 100;
    }
    b.changed();
  }

  /// Grams in (+) or out (−) of [karat] on the day [date], in [branch] (null = all).
  double netOn(String date, int karat, String? branch) => movements(branch)
          .where((m) => m.karat == karat && m.date == date && m.kind != MovementKind.opening)
          .fold<int>(0, (a, m) => a + _cg(m.grams)) /
      100;

  void openingChanged(String branch, int karat, double from, double to) {
    if (_cg(from) == _cg(to)) return;
    openingEdits.add(Movement(MovementKind.opening, karat, (_cg(to) - _cg(from)) / 100, b.clock.now(), _actor, branch));
  }

  /// Everything that changed the stock of [branch] (null = all), newest first.
  List<Movement> movements(String? branch) {
    final out = <Movement>[];
    DateTime day(String date, DateTime? at) => at?.toLocal() ?? DateTime.parse(date);
    for (final s in b.salesT.values) {
      final at = day(s.date, s.createdAt), by = who(s.createdBy, s.createdByEmail), br = of(s.id);
      out.add(Movement(MovementKind.sale, s.karat, -s.weight, at, by, br, timed: s.createdAt != null, day: s.date));
      if (s.returnedAt case final r?) {
        out.add(Movement(MovementKind.saleReturn, s.karat, s.weight, r.toLocal(), '', br));
      } else if (s.deletedAt case final d?) {
        out.add(Movement(MovementKind.saleDeleted, s.karat, s.weight, d.toLocal(), '', br, day: s.date));
      }
    }
    for (final p in b.purchasesT.values) {
      final br = of(p.id);
      out.add(Movement(MovementKind.purchase, p.karat, p.weight, day(p.date, p.createdAt), who(p.createdBy), br, timed: p.createdAt != null, day: p.date));
      if (p.deletedAt case final d?) out.add(Movement(MovementKind.purchaseDeleted, p.karat, -p.weight, d.toLocal(), '', br, day: p.date));
    }
    for (final t in transfers) {
      for (final (k, g) in t.grams) {
        out.add(Movement(MovementKind.sent, k, -g, t.at, t.by, t.from, other: t.to, otherName: names[t.to] ?? ''));
        if (t.receivedAt case final at?) out.add(Movement(MovementKind.received, k, g, at, t.receivedBy, t.to, other: t.from, otherName: names[t.from] ?? ''));
      }
    }
    out.addAll(openingEdits);
    return [for (final m in out) if (branch == null || m.branch == branch) m]..sort((a, b) => b.at.compareTo(a.at));
  }

  /// Grams moved in (+) or out (−) of [branch] (null = the whole shop, where
  /// only goods still on the way are missing).
  double moved(int karat, String? branch) {
    var cg = 0;
    for (final t in transfers) {
      for (final (k, g) in t.grams) {
        if (k != karat) continue;
        if (branch == null) {
          if (!t.received) cg -= _cg(g);
        } else {
          if (t.from == branch) cg -= _cg(g);
          if (t.to == branch && t.received) cg += _cg(g);
        }
      }
    }
    return cg / 100;
  }

  /// Opening grams as the current view sees them.
  Map<int, double> get opening {
    if (view case final v?) return openingOf(v);
    return {
      for (final k in {...b.openingT.keys, for (final o in openings.values) ...o.keys}) k: (_cg(b.openingT[k] ?? 0) + openings.values.fold<int>(0, (a, o) => a + _cg(o[k] ?? 0))) / 100,
    };
  }

  Map<int, double> openingOf(String branch) => branch == main ? b.openingT : openings[branch] ??= {};

  double stockOf(String branch, int karat) {
    var cg = _cg(openingOf(branch)[karat] ?? 0) + _cg(moved(karat, branch));
    for (final p in b.purchasesT.values) {
      if (p.karat == karat && p.deletedAt == null && of(p.id) == branch) cg += _cg(p.weight);
    }
    for (final s in b.salesT.values) {
      if (s.karat == karat && s.counts && of(s.id) == branch) cg -= _cg(s.weight);
    }
    return cg / 100;
  }

  /// Sends chosen pieces, or [grams] of one [karat], from [from] to [to].
  void send({required String from, required String to, List<String> pieceIds = const [], int karat = 21, double grams = 0}) {
    if (!sendFrom.contains(from)) throw DataException.permission;
    if (from == to) throw const DataException('invalid', 'اختر فرعين مختلفين');
    final List<(int, double)> items;
    if (pieceIds.isNotEmpty) {
      final ps = [for (final p in b.pieces.available) if (pieceIds.contains(p.id) && of(p.id) == from && !inTransit(p.id)) p];
      if (ps.length != pieceIds.length) throw const DataException('invalid', 'بعض القطع لم تعد متوفرة في هذا الفرع');
      items = [for (final p in ps) (p.karat, p.weight)];
    } else {
      if (!(grams > 0)) throw const DataException('invalid', 'أدخل وزناً صحيحاً');
      if (_cg(grams) > _cg(stockOf(from, karat))) throw const DataException('invalid', 'الوزن أكبر من مخزون الفرع');
      items = [(karat, grams)];
    }
    transfers.add(Transfer(id: newId(), from: from, to: to, pieceIds: List.of(pieceIds), grams: items, at: b.clock.now(), by: _actor));
    b.changed();
  }

  void confirm(String id) {
    final t = transfers.firstWhere((t) => t.id == id && !t.received);
    if (!canReceive(t.to)) throw DataException.permission;
    t.received = true;
    t.receivedAt = b.clock.now();
    t.receivedBy = _actor;
    for (final p in t.pieceIds) {
      _of[p] = t.to;
    }
    b.changed();
  }
}

enum StockMode { grams, pieces, both }

class Transfer {
  Transfer({required this.id, required this.from, required this.to, required this.pieceIds, required this.grams, required this.at, this.by = ''});
  final DateTime at;
  final String by;
  DateTime? receivedAt;
  String receivedBy = '';
  final String id;
  final String from;
  final String to;
  final List<String> pieceIds;

  /// (karat, grams) per piece, or the single weight moved.
  final List<(int, double)> grams;
  bool received = false;

  double get total => grams.fold<int>(0, (a, x) => a + (x.$2 * 100).round()) / 100;
}

enum MovementKind { sale, saleReturn, saleDeleted, purchase, purchaseDeleted, sent, received, opening }

/// One line of «سجل الحركة»: [grams] in (+) or out (−).
class Movement {
  Movement(this.kind, this.karat, this.grams, this.at, this.by, this.branch, {this.other, this.otherName = '', this.timed = true, String? day}) : date = day ?? isoDate(at);

  /// The day of the record (`yyyy-mm-dd`), as the reports count it.
  final String date;
  final MovementKind kind;
  final int karat;
  final double grams;
  final DateTime at;
  final String by;
  final String branch;

  /// The other branch of a transfer.
  final String? other;
  final String otherName;

  /// False when only the day is known.
  final bool timed;

  String get title => switch (kind) {
    MovementKind.sale => 'بيع',
    MovementKind.saleReturn => 'مرتجع',
    MovementKind.saleDeleted => 'حذف بيع',
    MovementKind.purchase => 'شراء',
    MovementKind.purchaseDeleted => 'حذف شراء',
    MovementKind.sent => 'نقل إلى $otherName',
    MovementKind.received => 'استلام من $otherName',
    MovementKind.opening => 'تعديل الرصيد الافتتاحي',
  };
}
