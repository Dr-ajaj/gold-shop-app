/// Records of the shop tools (REFERENCE §26): الكسر (scrap purchases) and
/// الورشة (workshops and their moves). Kept apart from sales and purchases:
/// nothing here takes part in the base calculation, the month comparison,
/// the stock or the cash close.
library;

import 'common.dart';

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
    createdBy: r['created_by'] as String?,
    createdAt: dtOrNull(r['created_at']),
    updatedAt: dtOrNull(r['updated_at']),
    deletedAt: dtOrNull(r['deleted_at']),
  );
  factory ScrapPurchase.fromJson(Map<String, Object?> j) => ScrapPurchase.fromRow(j);
}

// ---------------------------------------------------------------- الورشة

/// One workshop (ورشة). [number] and [phone] are both optional.
class Workshop {
  const Workshop({
    required this.id,
    required this.name,
    this.number,
    this.phone,
    this.note = '',
    this.createdAt,
    this.deletedAt,
  });

  factory Workshop.create({required String name, String? number, String? phone, String note = ''}) =>
      Workshop(id: newId(), name: name.trim(), number: _blank(number), phone: _blank(phone), note: note);

  final String id;
  final String name;
  final String? number;
  final String? phone;
  final String note;
  final DateTime? createdAt;
  final DateTime? deletedAt;

  Workshop copyWith({String? name, String? Function()? number, String? Function()? phone, DateTime? Function()? deletedAt, DateTime? createdAt}) =>
      Workshop(
        id: id,
        name: name ?? this.name,
        number: number != null ? _blank(number()) : this.number,
        phone: phone != null ? _blank(phone()) : this.phone,
        note: note,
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
    createdAt: dtOrNull(r['created_at']),
    deletedAt: dtOrNull(r['deleted_at']),
  );
  factory Workshop.fromJson(Map<String, Object?> j) => Workshop.fromRow(j);
}

String? _blank(String? s) => (s == null || s.trim().isEmpty) ? null : s.trim();

/// تسليم دهب (gold out to the workshop), استلام شغل (work back, with loss and
/// wage), دفع أجور (wages paid).
enum MoveKind {
  goldOut('out', 'تسليم دهب'),
  workIn('in', 'استلام شغل'),
  wagePaid('pay', 'دفع أجور');

  const MoveKind(this.code, this.label);
  final String code;
  final String label;

  static MoveKind from(Object? v) => values.firstWhere((k) => k.code == v, orElse: () => goldOut);
}

/// One workshop move. Weights in grams, money in USD.
/// * goldOut: [weight] given.
/// * workIn: [weight] received, [loss] (هالك), [wage] owed for the work.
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
    amount: kind == MoveKind.wagePaid ? amount : 0,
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

  /// USD this move adds to the wages owed to the workshop.
  double get wageDelta => switch (kind) {
    MoveKind.goldOut => 0,
    MoveKind.workIn => wage,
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

/// Where a workshop stands: gold it holds (g) and wages owed (USD).
class WorkshopBalance {
  const WorkshopBalance(this.goldUnits, this.wageCents);
  final int goldUnits;
  final int wageCents;
  double get gold => goldUnits / 10000;
  double get wage => wageCents / 100;
  bool get settled => goldUnits == 0 && wageCents == 0;

  WorkshopBalance operator +(WorkshopMove m) =>
      WorkshopBalance(goldUnits + _g(m.goldDelta), wageCents + _c(m.wageDelta));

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
  atWorkshop('workshop', 'بالورشة'),
  ready('ready', 'جاهز'),
  delivered('delivered', 'تسلّم');

  const OrderStatus(this.code, this.label);
  final String code;
  final String label;
  static OrderStatus from(Object? v) => values.firstWhere((s) => s.code == v, orElse: () => fresh);

  /// The step after this one (null when delivered).
  OrderStatus? get next => this == delivered ? null : values[index + 1];
}

/// One custom order or repair. Money in USD, weights in grams.
/// * custom: [title] = what the customer wants, [weight] = approximate,
///   [deposit] = عربون, [price] = agreed price (optional).
/// * repair: [title] = the piece, [weight] = weight received, [problem],
///   [price] = the fee, [deposit] = paid upfront.
/// Delivering does not record a sale: the sale is entered as usual.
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
  final String? createdBy;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? deletedAt;

  /// Still to collect (price − deposit), never below zero; 0 without a price.
  double get remaining => price > deposit ? price - deposit : 0;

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
    if (deletedAt != null) 'deleted_at': deletedAt!.toUtc().toIso8601String(),
  };

  Map<String, Object?> toJson() => {
    ...toRow(''),
    'created_by': createdBy,
    'created_at': createdAt?.toUtc().toIso8601String(),
    'updated_at': updatedAt?.toUtc().toIso8601String(),
    'deleted_at': deletedAt?.toUtc().toIso8601String(),
  }..remove('shop_id');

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
