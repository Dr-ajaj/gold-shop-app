/// Local (in-memory) side of the shop tools: «الكسر» and «الورشة». The
/// Supabase backend uses these as its offline cache, like every other table.
/// Same rules as the server (v147): owner / manager only, and only while the
/// shop's tool is open.
library;

import '../contracts.dart';
import '../sync/feature_store.dart';
import 'fake_backend.dart';

/// Refusal while the tool is closed for this shop.
const toolLocked = DataException('tool_locked', 'هذه الأداة مقفلة لهذا المحل', 'هذه الأداة غير مفعّلة لهذا المحل');

void _requireTool(FakeBackend b, String key) {
  b.require((r) => r.isAdmin);
  if (!b.features.isOpen(key)) throw toolLocked;
}

class FakeScrap implements ScrapRepository {
  FakeScrap(this.b);
  final FakeBackend b;

  @override
  Stream<List<ScrapPurchase>> watchScrap({DateRange? range}) => b.hub.watch(() {
    if (b.role == null || !b.role!.canSeeAllSales) return const <ScrapPurchase>[];
    return b.scrapT.values.where((s) => s.deletedAt == null && b.inView(s.id) && (range == null || range.contains(s.date))).toList()
      ..sort((x, y) {
        final d = y.date.compareTo(x.date);
        return d != 0 ? d : (y.createdAt ?? DateTime(0)).compareTo(x.createdAt ?? DateTime(0));
      });
  });

  String _sum(ScrapPurchase s) => tx('كسر: ${f2(s.weight)} غ عيار ${s.karat} · ${f2(s.price)} \$/غ', 'كسر: ${f2(s.weight)} جم عيار ${s.karat} · ${f2(s.price)} \$/جم');

  @override
  Future<ScrapPurchase> add(ScrapPurchase s) async {
    _requireTool(b, Features.scrap);
    final x = s.copyWith(createdAt: b.clock.now(), createdBy: b.auth.current.user?.id);
    b.scrapT[x.id] = x;
    b.wrote('scrap_purchases', 'upsert', x.toRow(''));
    b.log(ActivityAction.add, 'scrap_purchases', x.id, NumMask.raw(() => _sum(x)));
    b.changed();
    return x;
  }

  @override
  Future<ScrapPurchase> update(ScrapPurchase s) async {
    _requireTool(b, Features.scrap);
    final old = b.scrapT[s.id];
    if (old == null) throw DataException.notFound;
    final x = old.edited(s);
    b.scrapT[x.id] = x;
    b.wrote('scrap_purchases', 'upsert', x.toRow(''));
    b.log(ActivityAction.edit, 'scrap_purchases', x.id, NumMask.raw(() => _sum(x)));
    b.changed();
    return x;
  }

  @override
  Future<void> delete(String id) async {
    _requireTool(b, Features.scrap);
    final s = b.scrapT[id];
    if (s == null) throw DataException.notFound;
    final x = s.copyWith(deletedAt: () => b.clock.now());
    b.scrapT[id] = x;
    b.wrote('scrap_purchases', 'upsert', x.toRow(''));
    b.log(ActivityAction.delete, 'scrap_purchases', id, NumMask.raw(() => _sum(s)));
    b.changed();
  }
}

class FakeWorkshops implements WorkshopRepository {
  FakeWorkshops(this.b);
  final FakeBackend b;

  bool get _canSee => b.role != null && b.role!.canSeeAllSales;

  @override
  Stream<List<Workshop>> watchWorkshops() => b.hub.watch(() {
    if (!_canSee) return const <Workshop>[];
    return b.workshopsT.values.where((w) => w.deletedAt == null && b.inView(w.id)).toList()
      ..sort((x, y) => (x.createdAt ?? DateTime(0)).compareTo(y.createdAt ?? DateTime(0)));
  });

  @override
  Stream<List<WorkshopMove>> watchMoves({String? workshopId}) => b.hub.watch(() {
    if (!_canSee) return const <WorkshopMove>[];
    return b.workshopMovesT.values
        .where((m) => m.deletedAt == null && b.inView(m.workshopId) && (workshopId == null || m.workshopId == workshopId))
        .toList()
      ..sort((x, y) {
        final d = y.date.compareTo(x.date);
        return d != 0 ? d : (y.createdAt ?? DateTime(0)).compareTo(x.createdAt ?? DateTime(0));
      });
  });

  @override
  Future<Workshop> saveWorkshop(Workshop w) async {
    _requireTool(b, Features.workshop);
    if (w.name.trim().isEmpty) throw const DataException('invalid', 'اكتب اسم الورشة');
    final old = b.workshopsT[w.id];
    final max = b.features.limit(Features.workshop, 'workshops');
    if (old == null && max != null && b.workshopsT.values.where((x) => x.deletedAt == null).length >= max) {
      throw DataException('feature_limit', pieceLimitMessage('workshops', max));
    }
    final x = old == null ? w.copyWith(createdAt: b.clock.now()) : w.copyWith(createdAt: old.createdAt);
    b.workshopsT[x.id] = x;
    b.wrote('workshops', 'upsert', x.toRow(''));
    b.log(old == null ? ActivityAction.add : ActivityAction.edit, 'workshops', x.id, 'ورشة: ${x.name}');
    b.changed();
    return x;
  }

  @override
  Future<void> deleteWorkshop(String id) async {
    _requireTool(b, Features.workshop);
    final w = b.workshopsT[id];
    if (w == null) throw DataException.notFound;
    final bal = WorkshopBalance.of(b.workshopMovesT.values.where((m) => m.workshopId == id));
    if (!bal.settled) throw DataException('not_settled', tx('للورشة حساب مفتوح. أغلق الحساب أولاً', 'للورشة حساب مفتوح. أغلق الحساب أولاً'));
    final x = w.copyWith(deletedAt: () => b.clock.now());
    b.workshopsT[id] = x;
    b.wrote('workshops', 'upsert', x.toRow(''));
    b.log(ActivityAction.delete, 'workshops', id, 'ورشة: ${w.name}');
    b.changed();
  }

  String _money(double v, WageUnit u) => u == WageUnit.usd ? '${f2(v)} \$' : tx('${f4(v)} غ', '${f4(v)} جم');

  String _sum(WorkshopMove m) {
    final w = b.workshopsT[m.workshopId]?.name ?? '';
    return switch (m.kind) {
      MoveKind.goldOut => tx('تسليم ذهب لـ$w: ${f2(m.weight)} غ', 'تسليم ذهب لـ$w: ${f2(m.weight)} جم'),
      MoveKind.workIn => tx('استلام مشغولات من $w: ${f2(m.weight)} غ · ذهب مكسور ${f4(m.loss)} · أجرة ${_money(m.wage, m.wageUnit)}', 'استلام مشغولات من $w: ${f2(m.weight)} جم · ذهب مكسور ${f4(m.loss)} · أجرة ${_money(m.wage, m.wageUnit)}'),
      MoveKind.wagePaid => 'دفع أجور لـ$w: ${_money(m.amount, m.wageUnit)}',
    };
  }

  @override
  Future<WorkshopMove> addMove(WorkshopMove m) async {
    _requireTool(b, Features.workshop);
    final w = b.workshopsT[m.workshopId];
    if (w == null || w.deletedAt != null) throw DataException.notFound;
    final x = m.copyWith(createdAt: b.clock.now(), createdBy: b.auth.current.user?.id);
    b.workshopMovesT[x.id] = x;
    b.wrote('workshop_moves', 'upsert', x.toRow(''));
    b.log(ActivityAction.add, 'workshop_moves', x.id, NumMask.raw(() => _sum(x)));
    b.changed();
    return x;
  }

  @override
  Future<void> deleteMove(String id) async {
    _requireTool(b, Features.workshop);
    final m = b.workshopMovesT[id];
    if (m == null) throw DataException.notFound;
    final x = m.copyWith(deletedAt: () => b.clock.now());
    b.workshopMovesT[id] = x;
    b.wrote('workshop_moves', 'upsert', x.toRow(''));
    b.log(ActivityAction.delete, 'workshop_moves', id, NumMask.raw(() => _sum(m)));
    b.changed();
  }
}

/// «التفصيل» and «التصليح» share one table (`shop_orders`, kind custom|repair);
/// each kind is gated by its own switch.
class FakeOrders implements OrdersRepository {
  FakeOrders(this.b);
  final FakeBackend b;

  static String _key(OrderKind k) => k == OrderKind.repair ? Features.repairs : Features.customOrders;

  @override
  Stream<List<ShopOrder>> watchOrders(OrderKind kind) => b.hub.watch(() {
    if (b.role == null || !b.role!.canSeeAllSales) return const <ShopOrder>[];
    return b.ordersT.values.where((o) => o.deletedAt == null && b.inView(o.id) && o.kind == kind).toList()
      ..sort((x, y) {
        // open first, then by due date (soonest), then newest.
        final dx = x.status == OrderStatus.delivered ? 1 : 0, dy = y.status == OrderStatus.delivered ? 1 : 0;
        if (dx != dy) return dx - dy;
        final a = x.dueDate ?? '9999', c = y.dueDate ?? '9999';
        final d = dx == 1 ? c.compareTo(a) : a.compareTo(c);
        return d != 0 ? d : y.date.compareTo(x.date);
      });
  });

  String _sum(ShopOrder o) => [
    '${o.kind == OrderKind.repair ? tx('تصليح', 'إصلاح') : 'تفصيل'}: ${o.title} · ${o.status.label}',
    // The Saudi base: what the delivery did to the books.
    if (o.settled && o.saleId != null) tx('بيع ${f2(o.weight)} غ عيار ${o.karat}', 'بيع ${f2(o.weight)} جم عيار ${o.karat}'),
    if (o.settled && o.debtId != null) tx('الباقي على الحساب', 'المتبقي على الحساب'),
    if (o.addedWeight > 0) tx('ذهب من المحل ${f2(o.addedWeight)} غ عيار ${o.addedKarat}', 'ذهب من المحل ${f2(o.addedWeight)} جم عيار ${o.addedKarat}'),
  ].join(' · ');

  @override
  Future<ShopOrder> save(ShopOrder o) async {
    _requireTool(b, _key(o.kind));
    if (o.title.trim().isEmpty) throw DataException('invalid', tx('اكتب تفاصيل الطلب', 'أدخل تفاصيل الطلب'));
    final old = b.ordersT[o.id];
    final x = old == null
        ? o.copyWith(createdAt: b.clock.now(), createdBy: b.auth.current.user?.id)
        : o.copyWith(createdAt: old.createdAt, createdBy: old.createdBy);
    b.ordersT[x.id] = x;
    b.wrote('shop_orders', 'upsert', x.toRow(''));
    b.log(old == null ? ActivityAction.add : ActivityAction.edit, 'shop_orders', x.id, _sum(x));
    b.changed();
    return x;
  }

  @override
  Future<void> delete(String id) async {
    final o = b.ordersT[id];
    if (o == null) throw DataException.notFound;
    _requireTool(b, _key(o.kind));
    // A delivered order's sale stays in the books: it goes first.
    if (o.saleId case final sale? when b.salesT[sale]?.counts ?? false) {
      throw DataException('has_sale', tx('سُجّل بيع عند تسليم هذا الطلب. احذف البيع من المبيعات أولاً', 'سُجّلت عملية بيع عند تسليم هذا الطلب. احذف عملية البيع أولاً'));
    }
    final x = o.copyWith(deletedAt: () => b.clock.now());
    b.ordersT[id] = x;
    b.wrote('shop_orders', 'upsert', x.toRow(''));
    b.log(ActivityAction.delete, 'shop_orders', id, _sum(o));
    b.changed();
  }
}
