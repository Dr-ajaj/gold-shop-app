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
  static const names = {olaya: 'فرع العليا', malaz: 'فرع الملز'};

  /// The branch this install belongs to.
  String device = olaya;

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

  /// Opening grams of the second branch (the first one keeps `openingT`).
  final Map<int, double> openingSecond = {18: 150, 21: 400, 24: 100};
  final List<Transfer> transfers = [];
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
    return m == null ? device : of(m.id);
  }

  /// What the screens show; null = all branches.
  String? get view => lockedTo ?? _picked;

  /// Where a new record goes.
  String get writeBranch => view ?? device;

  void show(String? branch) {
    _picked = branch;
    b.changed();
  }

  String of(String id) => _of[id] ?? writeBranch;
  bool visible(String id) => view == null || of(id) == view;

  void assign(String id, String branch) => _of[id] = branch;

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
    var i = 0;
    for (final ids in [b.salesT.keys, b.purchasesT.keys, b.pieces.piecesT.keys]) {
      for (final id in ids) {
        _of[id] = i++ % 3 == 2 ? malaz : olaya;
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
    if (view == olaya) return b.openingT;
    if (view == malaz) return openingSecond;
    return {
      for (final k in {...b.openingT.keys, ...openingSecond.keys}) k: (_cg(b.openingT[k] ?? 0) + _cg(openingSecond[k] ?? 0)) / 100,
    };
  }

  double stockOf(String branch, int karat) {
    var cg = _cg((branch == olaya ? b.openingT : openingSecond)[karat] ?? 0) + _cg(moved(karat, branch));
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
    transfers.add(Transfer(id: newId(), from: from, to: to, pieceIds: List.of(pieceIds), grams: items));
    b.changed();
  }

  void confirm(String id) {
    final t = transfers.firstWhere((t) => t.id == id && !t.received);
    if (!canReceive(t.to)) throw DataException.permission;
    t.received = true;
    for (final p in t.pieceIds) {
      _of[p] = t.to;
    }
    b.changed();
  }
}

enum StockMode { grams, pieces, both }

class Transfer {
  Transfer({required this.id, required this.from, required this.to, required this.pieceIds, required this.grams});
  final String id;
  final String from;
  final String to;
  final List<String> pieceIds;

  /// (karat, grams) per piece, or the single weight moved.
  final List<(int, double)> grams;
  bool received = false;

  double get total => grams.fold<int>(0, (a, x) => a + (x.$2 * 100).round()) / 100;
}
