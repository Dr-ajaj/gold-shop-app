import '../contracts.dart';
import '../sync/feature_store.dart' show Features;
import 'fake_backend.dart';

/// «الأفرع» (REFERENCE §44; v188 on the server): which branch owns each record,
/// what the screen is showing, and goods moved between branches. In memory for
/// the showcase account, the offline cache of a real Saudi shop. A shop without
/// a second branch, or with the tool closed, behaves as if there were none.
class BranchStore {
  BranchStore(this.b);
  final FakeBackend b;

  static const olaya = 'b1';
  static const malaz = 'b2';

  /// Branch id → name, the main branch first. A record whose branch is not
  /// known belongs to the main one.
  final Map<String, String> names = {};
  String get main => names.keys.firstOrNull ?? '';

  /// The tool is open for the shop.
  bool get open => b.features.isOpen(Features.branches);

  /// More than one branch: only then the screens speak of branches.
  bool get active => names.length > 1 && open;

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
    if (!active || isOwner) return null;
    final m = _me;
    if (m != null && allBranchMembers.contains(m.id)) return null;
    return m == null ? device ?? main : of(m.id);
  }

  /// What the screens show; null = all branches.
  String? get view => active ? lockedTo ?? (names.containsKey(_picked) ? _picked : null) : null;

  /// Where a new record goes.
  String get writeBranch => view ?? device ?? main;

  void show(String? branch) {
    _picked = branch;
    b.changed();
  }

  String of(String id) => _of[id] ?? main;
  bool visible(String id) => view == null || of(id) == view;

  /// Puts a record in [branch]. The server keeps no row for the main one's.
  void assign(String id, String branch) {
    if (!active || of(id) == branch) return;
    _of[id] = branch;
    _put('branch_of', {'id': id, 'branch_id': branch});
  }

  static const _owned = {'sales', 'purchases', 'customers', 'display_pieces', 'expenses', 'cash_closes', 'scrap_purchases', 'workshops', 'shop_orders'};

  /// Records that were here before: editing one never moves it.
  final Set<String> _seen = {};
  void _look() => _seen.addAll([
    for (final t in [b.salesT, b.purchasesT, b.customersT, b.pieces.piecesT, b.expensesT, b.closesT, b.scrapT, b.workshopsT, b.ordersT]) ...t.keys,
  ]);

  /// Called with every write, before it is queued: a new record belongs to the
  /// branch on the screen.
  void born(String table, String kind, Map<String, Object?> row) {
    if (!active || !_owned.contains(table) || !const {'upsert', 'sale', 'records'}.contains(kind)) return;
    final to = writeBranch;
    for (final r in kind == 'records' ? [...row['sales'] as List, ...row['purchases'] as List] : [row]) {
      final id = '${(r as Map)['id']}';
      if (_seen.add(id) && !_of.containsKey(id)) assign(id, to);
    }
  }

  /// Where an employee works; null = every branch.
  void place(String memberId, String? branch) {
    allBranchMembers.remove(memberId);
    branch == null ? allBranchMembers.add(memberId) : _of[memberId] = branch;
    _putStaff(memberId);
  }

  void allow(String memberId, {bool? send, bool? receive}) {
    if (send != null) send ? senders.add(memberId) : senders.remove(memberId);
    if (receive != null) receive ? receivers.add(memberId) : receivers.remove(memberId);
    _putStaff(memberId);
  }

  void _putStaff(String id) {
    b.require((r) => r == Role.owner);
    _put('branch_staff', {'id': id, 'branch_id': allBranchMembers.contains(id) ? null : of(id), 'can_send': senders.contains(id), 'can_receive': receivers.contains(id)});
    b.changed();
  }

  // -------------------------------------------------------------- server rows
  /// The server's rows as last read or written here, by table and key.
  final Map<String, Map<String, Map<String, Object?>>> rows = {for (final t in tables) t: {}};
  static const tables = ['branches', 'branch_of', 'branch_staff', 'branch_stock', 'opening_edits', 'transfers'];

  /// `branch_stock` is keyed by branch and karat, everything else by id.
  static String keyOf(String table, Map<String, Object?> r) => table == 'branch_stock' ? '${r['branch_id']}|${r['karat']}' : '${r['id']}';

  void _put(String table, Map<String, Object?> row, {String kind = 'upsert'}) {
    final k = keyOf(table, row);
    rows[table]![k] = {...?rows[table]![k], ...row};
    b.wrote(table, kind, row);
  }

  void clear() {
    for (final t in rows.values) {
      t.clear();
    }
    _picked = null;
    _seen.clear();
    rebuild();
  }

  /// Everything above from [rows], after they were read again.
  void rebuild() {
    _look();
    List<Map<String, Object?>> all(String t) => rows[t]!.values.toList();
    int cmp(Map<String, Object?> x, Map<String, Object?> y) => '${x['created_at'] ?? '9'}'.compareTo('${y['created_at'] ?? '9'}');
    names
      ..clear()
      ..addAll({for (final r in all('branches')..sort((x, y) => x['main'] == y['main'] ? cmp(x, y) : (x['main'] == true ? -1 : 1))) '${r['id']}': '${r['name']}'});
    _of
      ..clear()
      ..addAll({for (final r in all('branch_of')) '${r['id']}': '${r['branch_id']}'});
    allBranchMembers.clear();
    senders.clear();
    receivers.clear();
    for (final r in all('branch_staff')) {
      final id = '${r['id']}';
      r['branch_id'] == null ? allBranchMembers.add(id) : _of[id] = '${r['branch_id']}';
      if (r['can_send'] == true) senders.add(id);
      if (r['can_receive'] == true) receivers.add(id);
    }
    openings.clear();
    weighed.clear();
    for (final r in all('branch_stock')) {
      final branch = '${r['branch_id']}', k = (r['karat'] as num).toInt();
      if (branch != main) (openings[branch] ??= {})[k] = numOr0(r['grams']);
      if (r['weighed'] != null) weighed[(branch, k)] = numOr0(r['weighed']);
    }
    openingEdits
      ..clear()
      ..addAll([
        for (final r in all('opening_edits')) Movement(MovementKind.opening, (r['karat'] as num).toInt(), numOr0(r['grams']), dtOrNull(r['created_at'])?.toLocal() ?? b.clock.now(), who(r['created_by'] as String?), '${r['branch_id']}'),
      ]);
    transfers
      ..clear()
      ..addAll([for (final r in all('transfers')..sort(cmp)) Transfer.fromRow(r, who, b.clock.now())]);
  }

  /// Most branches the shop's package allows; null = no limit known.
  int? get limit => _limit ?? b.features.limit(Features.branches, 'branches');
  set limit(int? v) => _limit = v;
  int? _limit;

  void add(String name) {
    b.require((r) => r == Role.owner);
    final n = name.trim();
    if (n.isEmpty) throw DataException('invalid', tr('اكتب اسم الفرع'));
    if (names.isNotEmpty && limit != null && names.length >= limit!) throw DataException('limit', tr('باقتك تسمح بعدد {0} من الأفرع', [limit]));
    if (names.isEmpty) _name(newId(), tr('الفرع الرئيسي'), isMain: true);
    _name(newId(), n);
    _look();
    b.changed();
  }

  void rename(String id, String name) {
    b.require((r) => r == Role.owner);
    if (name.trim().isEmpty || !names.containsKey(id)) return;
    _name(id, name.trim(), isMain: id == main);
    b.changed();
  }

  void _name(String id, String name, {bool isMain = false}) {
    names[id] = name;
    _put('branches', {'id': id, 'name': name, 'main': isMain, 'created_at': rows['branches']![id]?['created_at'] ?? b.clock.now().toUtc().toIso8601String()});
  }

  /// Splits the sample data over the two branches and adds their managers.
  void seed() {
    names.addAll(const {olaya: 'فرع العليا', malaz: 'فرع الملز'});
    device = olaya;
    openings[malaz] = {18: 150, 21: 400, 24: 100};
    // The sample workshops of the first branch still hold 41.5 g of its 21
    // (they count in the stock since 2026-12-28): its opening is that much
    // higher, so the sample stock does not go below zero.
    b.openingT[21] = (b.openingT[21] ?? 0) + 50;
    var i = 0;
    for (final ids in [b.salesT.keys, b.purchasesT.keys, b.pieces.piecesT.keys]) {
      for (final id in ids) {
        // The last seasons' sales and their buys stay together.
        _of[id] = id.startsWith('z') ? olaya : (i++ % 3 == 2 ? malaz : olaya);
      }
    }
    for (final ids in [b.expensesT.keys, b.scrapT.keys, b.workshopsT.keys, b.ordersT.keys]) {
      i = 0;
      for (final id in ids) {
        _of[id] = (i++).isEven ? olaya : malaz;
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
    _look();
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

  bool get canTransfer => active && b.features.isOpen(Features.branchTransfer) && (isOwner || sendFrom.isNotEmpty || names.keys.any(canReceive));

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
    _put('branch_stock', {'branch_id': branch, 'karat': karat, 'weighed': weighed[(branch, karat)]}, kind: 'branch_stock');
    b.changed();
  }

  /// Grams in (+) or out (−) of [karat] on the day [date], in [branch] (null = all).
  double netOn(String date, int karat, String? branch) => movements(branch)
          .where((m) => m.karat == karat && m.date == date && m.kind != MovementKind.opening)
          .fold<int>(0, (a, m) => a + _cg(m.grams)) /
      100;

  void openingChanged(String branch, int karat, double from, double to) {
    if (_cg(from) == _cg(to)) return;
    final by = (_cg(to) - _cg(from)) / 100;
    openingEdits.add(Movement(MovementKind.opening, karat, by, b.clock.now(), _actor, branch));
    _put('opening_edits', {'id': newId(), 'branch_id': branch, 'karat': karat, 'grams': by, 'created_at': b.clock.now().toUtc().toIso8601String()}, kind: 'insert');
    if (branch != main) _put('branch_stock', {'branch_id': branch, 'karat': karat, 'grams': to}, kind: 'branch_stock');
  }

  /// Everything that changed the stock of [branch] (null = all), newest first.
  List<Movement> movements(String? branch) {
    final out = <Movement>[];
    DateTime day(String date, DateTime? at) => at?.toLocal() ?? DateTime.parse(date);
    final ordered = {for (final o in b.ordersT.values) if (o.saleId != null && o.deletedAt == null) o.saleId!: o.title};
    for (final s in b.salesT.values) {
      final at = day(s.date, s.createdAt), by = who(s.createdBy, s.createdByEmail), br = of(s.id);
      final title = ordered[s.id];
      out.add(Movement(title == null ? MovementKind.sale : MovementKind.orderSale, s.karat, -s.weight, at, by, br, otherName: title ?? '', timed: s.createdAt != null, day: s.date));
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
    final shops = {for (final w in b.workshopsT.values) w.id: w.name};
    for (final m in b.workshopMovesT.values) {
      final k = m.karat;
      if (m.deletedAt != null || k == null || m.kind == MoveKind.wagePaid || !(m.weight > 0)) continue;
      final at = day(m.date, m.createdAt), give = m.kind == MoveKind.goldOut;
      out.add(Movement(give ? MovementKind.workshopOut : MovementKind.workshopIn, k, give ? -m.weight : m.weight, at, who(m.createdBy), of(m.workshopId),
          otherName: shops[m.workshopId] ?? '', timed: m.createdAt != null, day: m.date));
    }
    for (final o in b.ordersT.values) {
      final k = o.addedKarat;
      if (o.deletedAt != null || o.kind != OrderKind.repair || k == null || !(o.addedWeight > 0)) continue;
      out.add(Movement(MovementKind.repairGold, k, -o.addedWeight, day(o.date, o.createdAt), who(o.createdBy), of(o.id), otherName: o.title, timed: o.createdAt != null, day: o.date));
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
    final t = tools(karat, branch);
    cg += _cg(t.back) - _cg(t.out) - _cg(t.repair);
    return cg / 100;
  }

  /// Workshop and repair gold of [karat] in [branch] (null = the whole shop):
  /// grams handed to workshops ([out]), finished work received back ([back]),
  /// and shop gold put into repairs ([repair]). The Saudi base only: Dar
  /// Dahab has no branch store, so its stock never counts them.
  ({double out, double back, double repair}) tools(int karat, String? branch) {
    var out = 0, back = 0, repair = 0;
    for (final m in b.workshopMovesT.values) {
      if (m.deletedAt != null || m.karat != karat || (branch != null && of(m.workshopId) != branch)) continue;
      if (m.kind == MoveKind.goldOut) out += _cg(m.weight);
      if (m.kind == MoveKind.workIn) back += _cg(m.weight);
    }
    for (final o in b.ordersT.values) {
      if (o.deletedAt != null || o.kind != OrderKind.repair || o.addedKarat != karat || !(o.addedWeight > 0)) continue;
      if (branch == null || of(o.id) == branch) repair += _cg(o.addedWeight);
    }
    return (out: out / 100, back: back / 100, repair: repair / 100);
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
    final t = Transfer(id: newId(), from: from, to: to, pieceIds: List.of(pieceIds), grams: items, at: b.clock.now(), by: _actor);
    transfers.add(t);
    _put('transfers', t.toRow(), kind: 'insert');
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
      rows['branch_of']![p] = {'id': p, 'branch_id': t.to}; // the server does the same (receive_transfer)
    }
    rows['transfers']![id] = {...?rows['transfers']![id], 'received_at': t.receivedAt!.toUtc().toIso8601String()};
    b.wrote('transfers', 'receive', {'id': id});
    b.changed();
  }
}

enum StockMode { grams, pieces, both }

class Transfer {
  Transfer({required this.id, required this.from, required this.to, required this.pieceIds, required this.grams, required this.at, this.by = ''});
  factory Transfer.fromRow(Map<String, Object?> r, String Function(String?) who, DateTime now) => Transfer(
    id: '${r['id']}',
    from: '${r['from_branch']}',
    to: '${r['to_branch']}',
    pieceIds: [for (final x in r['pieces'] as List? ?? const []) '$x'],
    grams: [for (final x in r['grams'] as List) (((x as List)[0] as num).toInt(), numOr0(x[1]))],
    at: dtOrNull(r['created_at'])?.toLocal() ?? now,
    by: who(r['created_by'] as String?),
  )
    ..receivedAt = dtOrNull(r['received_at'])?.toLocal()
    ..received = r['received_at'] != null
    ..receivedBy = who(r['received_by'] as String?);

  Map<String, Object?> toRow() => {
    'id': id, 'from_branch': from, 'to_branch': to, 'pieces': pieceIds, //
    'grams': [for (final (k, g) in grams) [k, g]], 'created_at': at.toUtc().toIso8601String(),
  };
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

enum MovementKind { sale, saleReturn, saleDeleted, purchase, purchaseDeleted, sent, received, opening, workshopOut, workshopIn, repairGold, orderSale }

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
    MovementKind.workshopOut => 'تسليم ذهب لـ$otherName',
    MovementKind.workshopIn => 'استلام مشغولات من $otherName',
    MovementKind.repairGold => tx('ذهب مضاف لتصليح: $otherName', 'ذهب مضاف لإصلاح: $otherName'),
    MovementKind.orderSale => 'تسليم طلب تفصيل: $otherName',
  };
}
