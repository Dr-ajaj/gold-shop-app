/// Records of the shop tools (REFERENCE §26): الكسر (scrap purchases) and
/// الورشة (workshops and their moves). Kept apart from sales and purchases.
/// Dar Dahab: nothing here takes part in the base calculation, the month
/// comparison, the stock or the cash close. The Saudi base (2026-12-28):
/// workshop gold, repair gold, order money and cash wages do (see
/// `workshop_books.dart`).
library;

import 'package:gold_core/gold_core.dart' show tx, tr;
import 'common.dart';
import 'home_shop.dart';
import 'paid_by.dart';

// ---------------------------------------------------------------- الكسر

/// How the scrap discount is given: USD off every gram, or a percentage of
/// the gold price.
enum ScrapDiscount {
  perGram('gram'),
  percent('pct');

  const ScrapDiscount(this.code);
  final String code;

  static ScrapDiscount from(Object? v) => v == 'pct' ? percent : perGram;
}

/// USD per gram paid for scrap: the gold price less the discount.
/// NaN when the inputs make no sense (empty, negative, 100 % or more, or a
/// discount that leaves nothing).
double scrapPricePerGram(double goldPrice, ScrapDiscount mode, double discount) {
  if (!(goldPrice > 0) || !(discount >= 0)) return double.nan;
  final p = switch (mode) {
    ScrapDiscount.perGram => goldPrice - discount,
    ScrapDiscount.percent => discount < 100 ? goldPrice * (1 - discount / 100) : double.nan,
  };
  return p > 0 ? p : double.nan;
}

/// One scrap purchase (شراء كسر).
class ScrapPurchase {
  const ScrapPurchase({
    required this.id,
    required this.date,
    required this.karat,
    required this.goldPrice,
    required this.mode,
    required this.discount,
    required this.price,
    required this.weight,
    required this.total,
    this.note = '',
    this.customerId,
    this.paidBy,
    this.createdBy,
    this.createdAt,
    this.updatedAt,
    this.deletedAt,
  });

  /// [price] and [total] come from [scrapPricePerGram]; throws when invalid.
  factory ScrapPurchase.create({
    String? id,
    required String date,
    required int karat,
    required double goldPrice,
    required ScrapDiscount mode,
    required double discount,
    required double weight,
    String note = '',
    String? customerId,
    PaidBy? paidBy,
  }) {
    final price = scrapPricePerGram(goldPrice, mode, discount);
    if (!price.isFinite || !(weight > 0)) throw ArgumentError('bad scrap input');
    return ScrapPurchase(
      id: id ?? newId(),
      date: date,
      karat: karat,
      goldPrice: goldPrice,
      mode: mode,
      discount: discount,
      price: price,
      weight: weight,
      total: price * weight,
      note: note,
      customerId: customerId,
      paidBy: paidBy,
    );
  }

  final String id;
  final String date;
  final int karat;

  /// Gold price per gram the discount was taken from (USD).
  final double goldPrice;
  final ScrapDiscount mode;

  /// USD per gram, or percent, per [mode].
  final double discount;

  /// Scrap price per gram paid (USD).
  final double price;
  final double weight;

  /// USD paid in total (price × weight).
  final double total;
  final String note;
  final String? customerId;

  /// Drawer the money came out of (null = cash).
  final PaidBy? paidBy;
  final String? createdBy;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? deletedAt;

  ScrapPurchase copyWith({DateTime? Function()? deletedAt, DateTime? createdAt, String? createdBy}) => ScrapPurchase(
    id: id,
    date: date,
    karat: karat,
    goldPrice: goldPrice,
    mode: mode,
    discount: discount,
    price: price,
    weight: weight,
    total: total,
    note: note,
    customerId: customerId,
    paidBy: paidBy,
    createdBy: createdBy ?? this.createdBy,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt,
    deletedAt: deletedAt != null ? deletedAt() : this.deletedAt,
  );

  /// Same record with new inputs (edit); keeps id and stamps.
  ScrapPurchase edited(ScrapPurchase n) => ScrapPurchase(
    id: id,
    date: n.date,
    karat: n.karat,
    goldPrice: n.goldPrice,
    mode: n.mode,
    discount: n.discount,
    price: n.price,
    weight: n.weight,
    total: n.total,
    note: n.note,
    customerId: n.customerId,
    paidBy: n.paidBy,
    createdBy: createdBy,
    createdAt: createdAt,
    updatedAt: updatedAt,
    deletedAt: deletedAt,
  );

  Map<String, Object?> toRow(String shopId) => {
    'id': id,
    'shop_id': shopId,
    'date': date,
    'karat': karat,
    'gold_price': goldPrice,
    'discount_mode': mode.code,
    'discount': discount,
    'price': price,
    'weight': weight,
    'total': total,
    'note': note,
    'customer_id': customerId,
    ...PaidBy.toRow(paidBy),
    if (deletedAt != null) 'deleted_at': deletedAt!.toUtc().toIso8601String(),
  };

  Map<String, Object?> toJson() => {
    ...toRow(''),
    'created_by': createdBy,
    'created_at': createdAt?.toUtc().toIso8601String(),
    'updated_at': updatedAt?.toUtc().toIso8601String(),
    'deleted_at': deletedAt?.toUtc().toIso8601String(),
  }..remove('shop_id');

  factory ScrapPurchase.fromRow(Map<String, Object?> r) => ScrapPurchase(
    id: r['id'] as String,
    date: (r['date'] as String).substring(0, 10),
    karat: (r['karat'] as num).toInt(),
    goldPrice: numOr0(r['gold_price']),
    mode: ScrapDiscount.from(r['discount_mode']),
    discount: numOr0(r['discount']),
    price: numOr0(r['price']),
    weight: numOr0(r['weight']),
    total: numOr0(r['total']),
    note: (r['note'] as String?) ?? '',
    customerId: r['customer_id'] as String?,
    paidBy: PaidBy.fromRow(r),
    createdBy: r['created_by'] as String?,
    createdAt: dtOrNull(r['created_at']),
    updatedAt: dtOrNull(r['updated_at']),
    deletedAt: dtOrNull(r['deleted_at']),
  );
  factory ScrapPurchase.fromJson(Map<String, Object?> j) => ScrapPurchase.fromRow(j);
}

// ---------------------------------------------------------------- الورشة

/// What the workshop's wages are counted in: dollars or gold grams.
enum WageUnit {
  usd('usd', r'$'),
  gold('gold', 'غ');

  const WageUnit(this.code, this._sign);
  final String code;
  final String _sign;
  String get sign => this == gold ? tx('غ', 'جم') : _sign;

  static WageUnit from(Object? v) => v == 'gold' ? gold : usd;
}

/// Which weight the wage per gram is counted on at «استلام مشغولات»: the weight
/// received, or the weight with the loss (الذهب المكسور) added.
enum WageBasis {
  received('received', 'الوزن المستلم'),
  withLoss('with_loss', 'الوزن مع الذهب المكسور');

  const WageBasis(this.code, this._label);
  final String code;
  final String _label;
  String get label => tr(_label);

  static WageBasis from(Object? v) => v == 'with_loss' ? withLoss : received;
}

/// Grams rounded to 4 places, the precision of the gold balances.
double round4(double v) => (v * 10000).round() / 10000;

/// USD rounded to cents.
double round2(double v) => (v * 100).round() / 100;

/// «استلام مشغولات» numbers (Abdulrahman's calculation): received 10 g at a loss
/// rate of 0.085 → loss 0.85 g, and the workshop gives back 10.85 g of the
/// gold it holds. The wage is [wageRate] per gram of the [basis] weight, in
/// [unit] (cents for USD, 1/10000 g for gold). NaN parts when an input is not
/// a number or negative.
({double loss, double owed, double wage}) workInCalc({
  required double weight,
  required double lossRate,
  required double wageRate,
  required WageBasis basis,
  required WageUnit unit,
}) {
  if (!(weight >= 0) || !(lossRate >= 0) || !(wageRate >= 0)) {
    return (loss: double.nan, owed: double.nan, wage: double.nan);
  }
  final loss = round4(weight * lossRate);
  final base = basis == WageBasis.received ? weight : weight + loss;
  final raw = base * wageRate;
  return (loss: loss, owed: round4(weight + loss), wage: unit == WageUnit.usd ? round2(raw) : round4(raw));
}

/// One workshop (ورشة). [number] and [phone] are both optional.
/// The rates are this workshop's defaults for «استلام مشغولات» and can be changed
/// on any single move: [lossRate] grams of loss per gram received (e.g.
/// 0.085), [wageRate] wage per gram in [wageUnit], counted on [wageBasis].
/// [paidAtPickup]: the workshop takes its wages in full when the work is
/// collected, so nothing stays owed.
class Workshop {
  const Workshop({
    required this.id,
    required this.name,
    this.number,
    this.phone,
    this.note = '',
    this.lossRate = 0,
    this.wageRate = 0,
    this.wageUnit = WageUnit.usd,
    this.wageBasis = WageBasis.received,
    this.paidAtPickup = false,
    this.createdAt,
    this.deletedAt,
  });

  factory Workshop.create({
    required String name,
    String? number,
    String? phone,
    String note = '',
    double lossRate = 0,
    double wageRate = 0,
    WageUnit wageUnit = WageUnit.usd,
    WageBasis wageBasis = WageBasis.received,
    bool paidAtPickup = false,
  }) => Workshop(
    id: newId(),
    name: name.trim(),
    number: _blank(number),
    phone: _blank(phone),
    note: note,
    lossRate: lossRate,
    wageRate: wageRate,
    wageUnit: wageUnit,
    wageBasis: wageBasis,
    paidAtPickup: paidAtPickup,
  );

  final String id;
  final String name;
  final String? number;
  final String? phone;
  final String note;
  final double lossRate;
  final double wageRate;
  final WageUnit wageUnit;
  final WageBasis wageBasis;
  final bool paidAtPickup;
  final DateTime? createdAt;
  final DateTime? deletedAt;

  Workshop copyWith({
    String? name,
    String? Function()? number,
    String? Function()? phone,
    double? lossRate,
    double? wageRate,
    WageUnit? wageUnit,
    WageBasis? wageBasis,
    bool? paidAtPickup,
    DateTime? Function()? deletedAt,
    DateTime? createdAt,
  }) => Workshop(
    id: id,
    name: name ?? this.name,
    number: number != null ? _blank(number()) : this.number,
    phone: phone != null ? _blank(phone()) : this.phone,
    note: note,
    lossRate: lossRate ?? this.lossRate,
    wageRate: wageRate ?? this.wageRate,
    wageUnit: wageUnit ?? this.wageUnit,
    wageBasis: wageBasis ?? this.wageBasis,
    paidAtPickup: paidAtPickup ?? this.paidAtPickup,
    createdAt: createdAt ?? this.createdAt,
    deletedAt: deletedAt != null ? deletedAt() : this.deletedAt,
  );

  Map<String, Object?> toRow(String shopId) => {
    'id': id,
    'shop_id': shopId,
    'name': name,
    'number': number,
    'phone': phone,
    'note': note,
    'loss_rate': lossRate,
    'wage_rate': wageRate,
    'wage_unit': wageUnit.code,
    'wage_basis': wageBasis.code,
    'paid_at_pickup': paidAtPickup,
    if (deletedAt != null) 'deleted_at': deletedAt!.toUtc().toIso8601String(),
  };

  Map<String, Object?> toJson() => {
    ...toRow(''),
    'created_at': createdAt?.toUtc().toIso8601String(),
    'deleted_at': deletedAt?.toUtc().toIso8601String(),
  }..remove('shop_id');

  factory Workshop.fromRow(Map<String, Object?> r) => Workshop(
    id: r['id'] as String,
    name: (r['name'] as String?) ?? '',
    number: _blank(r['number'] as String?),
    phone: _blank(r['phone'] as String?),
    note: (r['note'] as String?) ?? '',
    lossRate: numOr0(r['loss_rate']),
    wageRate: numOr0(r['wage_rate']),
    wageUnit: WageUnit.from(r['wage_unit']),
    wageBasis: WageBasis.from(r['wage_basis']),
    paidAtPickup: r['paid_at_pickup'] == true,
    createdAt: dtOrNull(r['created_at']),
    deletedAt: dtOrNull(r['deleted_at']),
  );
  factory Workshop.fromJson(Map<String, Object?> j) => Workshop.fromRow(j);
}

/// Columns added by v150. A server without them (SQL not pasted yet) refuses
/// a row that carries them; [workshopRowForOldServer] drops them when that
/// loses no balance.
const workshopV150Columns = {'loss_rate', 'wage_rate', 'wage_unit', 'wage_basis', 'paid_at_pickup'};

/// [row] (a `workshops` or `workshop_moves` row) without the v150 columns, or
/// null when dropping them would change a balance (a wage counted in gold).
Map<String, Object?>? workshopRowForOldServer(Map<String, Object?> row) {
  if (row['wage_unit'] == 'gold' && row.containsKey('kind')) return null;
  return {for (final e in row.entries) if (!workshopV150Columns.contains(e.key)) e.key: e.value};
}

String? _blank(String? s) => (s == null || s.trim().isEmpty) ? null : s.trim();

/// تسليم ذهب (gold out to the workshop), استلام مشغولات (work back, with loss and
/// wage), دفع أجور (wages paid).
enum MoveKind {
  goldOut('out', 'تسليم ذهب', 'تسليم ذهب'),
  workIn('in', 'استلام مشغولات', 'استلام مشغولات'),
  wagePaid('pay', 'دفع أجور', 'دفع أجور');

  const MoveKind(this.code, this._label, this._saudi);
  final String code;
  final String _label, _saudi;
  String get label => tx(_label, _saudi);

  static MoveKind from(Object? v) => values.firstWhere((k) => k.code == v, orElse: () => goldOut);
}

/// One workshop move. Weights in grams; wages and payments in [wageUnit]
/// (USD, or gold grams).
/// * goldOut: [weight] given.
/// * workIn: [weight] received, [loss] (هالك), [wage] for the work and
///   [amount] of it paid at pickup (all of it when the workshop takes its
///   wages in full). [lossRate], [wageRate] and [wageBasis] are kept to show
///   how the numbers were reached.
/// * wagePaid: [amount] paid.
class WorkshopMove {
  const WorkshopMove({
    required this.id,
    required this.workshopId,
    required this.date,
    required this.kind,
    this.karat,
    this.weight = 0,
    this.loss = 0,
    this.wage = 0,
    this.amount = 0,
    this.wageUnit = WageUnit.usd,
    this.lossRate,
    this.wageRate,
    this.wageBasis,
    this.note = '',
    this.createdBy,
    this.createdAt,
    this.deletedAt,
  });

  factory WorkshopMove.create({
    required String workshopId,
    required String date,
    required MoveKind kind,
    int? karat,
    double weight = 0,
    double loss = 0,
    double wage = 0,
    double amount = 0,
    WageUnit wageUnit = WageUnit.usd,
    double? lossRate,
    double? wageRate,
    WageBasis? wageBasis,
    String note = '',
  }) => WorkshopMove(
    id: newId(),
    workshopId: workshopId,
    date: date,
    kind: kind,
    karat: kind == MoveKind.wagePaid ? null : karat,
    weight: kind == MoveKind.wagePaid ? 0 : weight,
    loss: kind == MoveKind.workIn ? loss : 0,
    wage: kind == MoveKind.workIn ? wage : 0,
    amount: kind == MoveKind.goldOut ? 0 : amount,
    wageUnit: kind == MoveKind.goldOut ? WageUnit.usd : wageUnit,
    lossRate: kind == MoveKind.workIn ? lossRate : null,
    wageRate: kind == MoveKind.workIn ? wageRate : null,
    wageBasis: kind == MoveKind.workIn ? wageBasis : null,
    note: note,
  );

  final String id;
  final String workshopId;
  final String date;
  final MoveKind kind;
  final int? karat;
  final double weight;
  final double loss;
  final double wage;
  final double amount;
  final WageUnit wageUnit;
  final double? lossRate;
  final double? wageRate;
  final WageBasis? wageBasis;
  final String note;
  final String? createdBy;
  final DateTime? createdAt;
  final DateTime? deletedAt;

  /// Grams this move adds to the gold held by the workshop (negative = back).
  double get goldDelta => switch (kind) {
    MoveKind.goldOut => weight,
    MoveKind.workIn => -(weight + loss),
    MoveKind.wagePaid => 0,
  };

  /// Wages this move adds to what is owed to the workshop, in [wageUnit].
  double get wageDelta => switch (kind) {
    MoveKind.goldOut => 0,
    MoveKind.workIn => wage - amount,
    MoveKind.wagePaid => -amount,
  };

  WorkshopMove copyWith({DateTime? Function()? deletedAt, DateTime? createdAt, String? createdBy}) => WorkshopMove(
    id: id,
    workshopId: workshopId,
    date: date,
    kind: kind,
    karat: karat,
    weight: weight,
    loss: loss,
    wage: wage,
    amount: amount,
    wageUnit: wageUnit,
    lossRate: lossRate,
    wageRate: wageRate,
    wageBasis: wageBasis,
    note: note,
    createdBy: createdBy ?? this.createdBy,
    createdAt: createdAt ?? this.createdAt,
    deletedAt: deletedAt != null ? deletedAt() : this.deletedAt,
  );

  Map<String, Object?> toRow(String shopId) => {
    'id': id,
    'shop_id': shopId,
    'workshop_id': workshopId,
    'date': date,
    'kind': kind.code,
    'karat': karat,
    'weight': weight,
    'loss': loss,
    'wage': wage,
    'amount': amount,
    'wage_unit': wageUnit.code,
    'loss_rate': lossRate,
    'wage_rate': wageRate,
    'wage_basis': wageBasis?.code,
    'note': note,
    if (deletedAt != null) 'deleted_at': deletedAt!.toUtc().toIso8601String(),
  };

  Map<String, Object?> toJson() => {
    ...toRow(''),
    'created_by': createdBy,
    'created_at': createdAt?.toUtc().toIso8601String(),
    'deleted_at': deletedAt?.toUtc().toIso8601String(),
  }..remove('shop_id');

  factory WorkshopMove.fromRow(Map<String, Object?> r) => WorkshopMove(
    id: r['id'] as String,
    workshopId: r['workshop_id'] as String,
    date: (r['date'] as String).substring(0, 10),
    kind: MoveKind.from(r['kind']),
    karat: (r['karat'] as num?)?.toInt(),
    weight: numOr0(r['weight']),
    loss: numOr0(r['loss']),
    wage: numOr0(r['wage']),
    amount: numOr0(r['amount']),
    wageUnit: WageUnit.from(r['wage_unit']),
    lossRate: numOrNull(r['loss_rate']),
    wageRate: numOrNull(r['wage_rate']),
    wageBasis: r['wage_basis'] == null ? null : WageBasis.from(r['wage_basis']),
    note: (r['note'] as String?) ?? '',
    createdBy: r['created_by'] as String?,
    createdAt: dtOrNull(r['created_at']),
    deletedAt: dtOrNull(r['deleted_at']),
  );
  factory WorkshopMove.fromJson(Map<String, Object?> j) => WorkshopMove.fromRow(j);
}

/// Sums in 1/10000 g and 1/100 $ (whole numbers) so long statements carry
/// no float drift.
int _g(double v) => (v * 10000).round();
int _c(double v) => (v * 100).round();

/// Where a workshop stands: gold it holds (g), wages owed in USD and wages
/// owed in gold (g).
class WorkshopBalance {
  const WorkshopBalance(this.goldUnits, this.wageCents, [this.wageGoldUnits = 0]);
  final int goldUnits;
  final int wageCents;
  final int wageGoldUnits;
  double get gold => goldUnits / 10000;
  double get wage => wageCents / 100;
  double get wageGold => wageGoldUnits / 10000;
  bool get settled => goldUnits == 0 && wageCents == 0 && wageGoldUnits == 0;

  WorkshopBalance operator +(WorkshopMove m) => m.wageUnit == WageUnit.gold
      ? WorkshopBalance(goldUnits + _g(m.goldDelta), wageCents, wageGoldUnits + _g(m.wageDelta))
      : WorkshopBalance(goldUnits + _g(m.goldDelta), wageCents + _c(m.wageDelta), wageGoldUnits);

  static const zero = WorkshopBalance(0, 0);

  /// Balance over [moves] (deleted ones skipped).
  static WorkshopBalance of(Iterable<WorkshopMove> moves) =>
      moves.where((m) => m.deletedAt == null).fold(zero, (b, m) => b + m);
}

/// Statement line: the move and the balance right after it.
typedef StatementLine = ({WorkshopMove move, WorkshopBalance after});

/// كشف حساب: oldest first, running balance.
List<StatementLine> workshopStatement(Iterable<WorkshopMove> moves) {
  final list = moves.where((m) => m.deletedAt == null).toList()
    ..sort((a, b) {
      final d = a.date.compareTo(b.date);
      return d != 0 ? d : (a.createdAt ?? DateTime(0)).compareTo(b.createdAt ?? DateTime(0));
    });
  var b = WorkshopBalance.zero;
  return [
    for (final m in list) (move: m, after: b = b + m),
  ];
}

// ------------------------------------------------- التفصيل والتصليح

/// طلب تفصيل (custom piece) or تصليح (repair).
enum OrderKind {
  custom('custom'),
  repair('repair');

  const OrderKind(this.code);
  final String code;
  static OrderKind from(Object? v) => v == 'repair' ? repair : custom;
}

/// جديد ← بالورشة ← جاهز ← تسلّم.
enum OrderStatus {
  fresh('new', 'جديد'),
  atWorkshop('workshop', 'بالورشة', 'في الورشة'),
  ready('ready', 'جاهز'),
  delivered('delivered', 'تسلّم', 'تم التسليم');

  const OrderStatus(this.code, this._label, [this._saudi]);
  final String code;
  final String _label;
  final String? _saudi;
  String get label => tx(_label, _saudi ?? _label);
  static OrderStatus from(Object? v) => values.firstWhere((s) => s.code == v, orElse: () => fresh);

  /// The step after this one (null when delivered).
  OrderStatus? get next => this == delivered ? null : values[index + 1];
}

/// One custom order or repair. Money in USD, weights in grams.
/// * custom: [title] = what the customer wants, [weight] = approximate,
///   [deposit] = paid upfront (العربون / المدفوع مقدماً), [price] = agreed
///   price (optional).
/// * repair: [title] = the piece, [weight] = weight received, [problem],
///   [price] = the fee, [deposit] = paid upfront. The customer's piece is
///   never stock; gold the shop adds ([addedKarat], [addedWeight]) leaves
///   the stock and [addedCharge] is charged on top of the fee.
///
/// Dar Dahab: delivering records nothing. The Saudi base (v197): delivering a
/// custom order records its sale ([saleId]); delivering a repair collects
/// [paidOnDelivery] or leaves the rest as the customer's debt ([debtId]).
class ShopOrder {
  const ShopOrder({
    required this.id,
    required this.kind,
    required this.date,
    required this.title,
    this.customerId,
    this.karat,
    this.weight = 0,
    this.problem = '',
    this.deposit = 0,
    this.price = 0,
    this.dueDate,
    this.status = OrderStatus.fresh,
    this.workshopId,
    this.note = '',
    this.saleId,
    this.deliveredOn,
    this.paidOnDelivery = 0,
    this.debtId,
    this.addedKarat,
    this.addedWeight = 0,
    this.addedCharge = 0,
    this.createdBy,
    this.createdAt,
    this.updatedAt,
    this.deletedAt,
  });

  factory ShopOrder.create({
    required OrderKind kind,
    required String date,
    required String title,
    String? customerId,
    int? karat,
    double weight = 0,
    String problem = '',
    double deposit = 0,
    double price = 0,
    String? dueDate,
    String? workshopId,
    String note = '',
    int? addedKarat,
    double addedWeight = 0,
    double addedCharge = 0,
  }) => ShopOrder(
    id: newId(),
    kind: kind,
    date: date,
    title: title.trim(),
    customerId: customerId,
    karat: karat,
    weight: weight,
    problem: problem.trim(),
    deposit: deposit,
    price: price,
    dueDate: _blank(dueDate),
    workshopId: workshopId,
    note: note,
    addedKarat: addedWeight > 0 ? addedKarat : null,
    addedWeight: addedWeight,
    addedCharge: addedCharge,
  );

  final String id;
  final OrderKind kind;

  /// Day the order was taken.
  final String date;
  final String title;
  final String? customerId;
  final int? karat;
  final double weight;
  final String problem;
  final double deposit;
  final double price;
  final String? dueDate;
  final OrderStatus status;
  final String? workshopId;
  final String note;

  /// The sale recorded when a custom order was delivered (Saudi base).
  final String? saleId;

  /// Day it was delivered (Saudi base); null before v197.
  final String? deliveredOn;

  /// Money taken at delivery (USD): a repair's rest paid then (a custom
  /// order's is in its sale).
  final double paidOnDelivery;

  /// The customer's debt left by a repair delivered on account.
  final String? debtId;

  /// Shop gold put into a repair: it leaves the stock.
  final int? addedKarat;
  final double addedWeight;

  /// What that gold costs the customer (USD), on top of the fee.
  final double addedCharge;
  final String? createdBy;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? deletedAt;

  /// What the customer pays in all: the price, and for a repair the shop
  /// gold added to it.
  double get total => kind == OrderKind.repair ? price + addedCharge : price;

  /// Still to collect (total − paid upfront), never below zero; 0 without a price.
  double get remaining => total > deposit ? total - deposit : 0;

  /// Paid upfront in full (a price is set and nothing is left).
  bool get paidInFull => total > 0 && deposit >= total;

  /// Delivered and settled through the Saudi base flow (sale or collection).
  bool get settled => status == OrderStatus.delivered && deliveredOn != null;

  /// Due date passed and not ready yet.
  bool overdue(String today) =>
      dueDate != null && dueDate!.compareTo(today) < 0 && (status == OrderStatus.fresh || status == OrderStatus.atWorkshop);

  ShopOrder copyWith({
    String? date,
    String? title,
    String? Function()? customerId,
    int? Function()? karat,
    double? weight,
    String? problem,
    double? deposit,
    double? price,
    String? Function()? dueDate,
    OrderStatus? status,
    String? Function()? workshopId,
    String? note,
    String? Function()? saleId,
    String? Function()? deliveredOn,
    double? paidOnDelivery,
    String? Function()? debtId,
    int? Function()? addedKarat,
    double? addedWeight,
    double? addedCharge,
    String? createdBy,
    DateTime? createdAt,
    DateTime? Function()? deletedAt,
  }) => ShopOrder(
    id: id,
    kind: kind,
    date: date ?? this.date,
    title: title ?? this.title,
    customerId: customerId != null ? customerId() : this.customerId,
    karat: karat != null ? karat() : this.karat,
    weight: weight ?? this.weight,
    problem: problem ?? this.problem,
    deposit: deposit ?? this.deposit,
    price: price ?? this.price,
    dueDate: dueDate != null ? _blank(dueDate()) : this.dueDate,
    status: status ?? this.status,
    workshopId: workshopId != null ? workshopId() : this.workshopId,
    note: note ?? this.note,
    saleId: saleId != null ? saleId() : this.saleId,
    deliveredOn: deliveredOn != null ? deliveredOn() : this.deliveredOn,
    paidOnDelivery: paidOnDelivery ?? this.paidOnDelivery,
    debtId: debtId != null ? debtId() : this.debtId,
    addedKarat: addedKarat != null ? addedKarat() : this.addedKarat,
    addedWeight: addedWeight ?? this.addedWeight,
    addedCharge: addedCharge ?? this.addedCharge,
    createdBy: createdBy ?? this.createdBy,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt,
    deletedAt: deletedAt != null ? deletedAt() : this.deletedAt,
  );

  Map<String, Object?> toRow(String shopId) => {
    'id': id,
    'shop_id': shopId,
    'kind': kind.code,
    'date': date,
    'title': title,
    'customer_id': customerId,
    'karat': karat,
    'weight': weight,
    'problem': problem,
    'deposit': deposit,
    'price': price,
    'due_date': dueDate,
    'status': status.code,
    'workshop_id': workshopId,
    'note': note,
    // v197 (Saudi base only): Dar Dahab's rows stay as they were.
    if (HomeShop.saudi || _v197Set) ...{
      'sale_id': saleId,
      'delivered_on': deliveredOn,
      'paid_on_delivery': paidOnDelivery,
      'debt_id': debtId,
      'added_karat': addedKarat,
      'added_weight': addedWeight,
      'added_charge': addedCharge,
    },
    if (deletedAt != null) 'deleted_at': deletedAt!.toUtc().toIso8601String(),
  };

  bool get _v197Set => saleId != null || deliveredOn != null || paidOnDelivery != 0 || debtId != null || addedWeight != 0 || addedCharge != 0;

  Map<String, Object?> toJson() => {
    ...toRow(''),
    'created_by': createdBy,
    'created_at': createdAt?.toUtc().toIso8601String(),
    'updated_at': updatedAt?.toUtc().toIso8601String(),
    'deleted_at': deletedAt?.toUtc().toIso8601String(),
  }..remove('shop_id');

  /// Columns added by v197.
  static const v197Columns = {'sale_id', 'delivered_on', 'paid_on_delivery', 'debt_id', 'added_karat', 'added_weight', 'added_charge'};

  /// [row] without the v197 columns for a server that lacks them, or null
  /// when that would lose something (a delivery, added gold): the write is
  /// then parked until the SQL is pasted.
  static Map<String, Object?>? rowForOldServer(Map<String, Object?> row) {
    bool empty(Object? v) => v == null || (v is num && v == 0);
    if (v197Columns.any((k) => !empty(row[k]))) return null;
    return {for (final e in row.entries) if (!v197Columns.contains(e.key)) e.key: e.value};
  }

  factory ShopOrder.fromRow(Map<String, Object?> r) => ShopOrder(
    id: r['id'] as String,
    kind: OrderKind.from(r['kind']),
    date: (r['date'] as String).substring(0, 10),
    title: (r['title'] as String?) ?? '',
    customerId: r['customer_id'] as String?,
    karat: (r['karat'] as num?)?.toInt(),
    weight: numOr0(r['weight']),
    problem: (r['problem'] as String?) ?? '',
    deposit: numOr0(r['deposit']),
    price: numOr0(r['price']),
    dueDate: (r['due_date'] as String?)?.substring(0, 10),
    status: OrderStatus.from(r['status']),
    workshopId: r['workshop_id'] as String?,
    note: (r['note'] as String?) ?? '',
    saleId: r['sale_id'] as String?,
    deliveredOn: (r['delivered_on'] as String?)?.substring(0, 10),
    paidOnDelivery: numOr0(r['paid_on_delivery']),
    debtId: r['debt_id'] as String?,
    addedKarat: (r['added_karat'] as num?)?.toInt(),
    addedWeight: numOr0(r['added_weight']),
    addedCharge: numOr0(r['added_charge']),
    createdBy: r['created_by'] as String?,
    createdAt: dtOrNull(r['created_at']),
    updatedAt: dtOrNull(r['updated_at']),
    deletedAt: dtOrNull(r['deleted_at']),
  );
  factory ShopOrder.fromJson(Map<String, Object?> j) => ShopOrder.fromRow(j);
}

// ------------------------------------------------------- تنبيه السعر

/// Limits for one karat (USD per gram); either may be null.
class PriceAlert {
  const PriceAlert({this.above, this.below});
  final double? above;
  final double? below;
  bool get isEmpty => above == null && below == null;

  Map<String, Object?> toJson() => {'above': above, 'below': below};
  factory PriceAlert.fromJson(Object? j) {
    if (j is! Map) return const PriceAlert();
    double? n(Object? v) => v is num && v > 0 ? v.toDouble() : null;
    return PriceAlert(above: n(j['above']), below: n(j['below']));
  }
}

/// A limit crossed by the current price.
typedef PriceHit = ({int karat, double price, bool up, double limit});

/// Limits crossed by [prices] (karat → USD per gram), karat order.
List<PriceHit> priceAlertHits(Map<int, PriceAlert> alerts, Map<int, double> prices) {
  final out = <PriceHit>[];
  for (final k in (alerts.keys.toList()..sort((a, b) => b.compareTo(a)))) {
    final a = alerts[k]!, p = prices[k];
    if (p == null || !(p > 0)) continue;
    if (a.above != null && p > a.above!) out.add((karat: k, price: p, up: true, limit: a.above!));
    if (a.below != null && p < a.below!) out.add((karat: k, price: p, up: false, limit: a.below!));
  }
  return out;
}
