import 'package:gold_core/gold_core.dart';

import 'common.dart';
import 'paid_by.dart';

/// One sale (table `sales` + its `sale_payments`).
///
/// Weights in grams, prices in USD per gram. [receivedUsd] is the signed sum
/// of [payments] at [rate] (see `receivedUSD` in gold_core) and is stored too.
class Sale {
  const Sale({
    required this.id,
    required this.date,
    required this.karat,
    required this.price,
    required this.weight,
    required this.receivedUsd,
    this.fee = 0,
    this.note = '',
    this.customerId,
    this.debtUsd = 0,
    this.payments = const [],
    this.rate,
    this.createdBy,
    this.createdByEmail,
    this.createdAt,
    this.updatedAt,
    this.deletedAt,
    this.returnedAt,
    this.exchangeId,
  });

  /// New sale with a fresh client id.
  factory Sale.create({
    required String date,
    required int karat,
    required double price,
    required double weight,
    required List<PaymentLine> payments,
    double? rate,
    double fee = 0,
    String note = '',
    String? customerId,
    double debtUsd = 0,
    String? exchangeId,
  }) => Sale(
    id: newId(),
    date: date,
    karat: karat,
    price: price,
    weight: weight,
    receivedUsd: receivedUSD(payments, rate ?? 1),
    fee: fee,
    note: note,
    customerId: customerId,
    debtUsd: debtUsd,
    payments: payments,
    rate: rate,
    exchangeId: exchangeId,
  );

  final String id;

  /// `yyyy-mm-dd`.
  final String date;
  final int karat;

  /// Purchase/base price, USD per gram.
  final double price;
  final double weight;
  final double receivedUsd;

  /// Fee in grams per gram (أجرة).
  final double fee;
  final String note;
  final String? customerId;

  /// Part of the price the customer still owes (USD).
  final double debtUsd;
  final List<PaymentLine> payments;

  /// SYP (new) per USD used for SYP payment lines.
  final double? rate;
  final String? createdBy;
  final String? createdByEmail;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? deletedAt;

  /// Set when the piece came back (مرتجع): kept in history, back in stock,
  /// left out of totals.
  final DateTime? returnedAt;

  /// Exchange (تبديل) this sale belongs to (its old gold is a [Purchase] with the same id).
  final String? exchangeId;

  bool get isDeleted => deletedAt != null;
  bool get isReturned => returnedAt != null;

  /// Counts in totals, stock and debts (not deleted, not returned).
  bool get counts => !isDeleted && !isReturned;

  /// Formulas of the owner's page (base, gross, net grams…).
  SaleCalc get calc_ => calc(price, weight, receivedUsd, fee);
  SaleInput get input => SaleInput(price: price, weight: weight, received: receivedUsd, fee: fee);
  MonthSale get monthSale => MonthSale(date: date, weight: weight, received: receivedUsd);

  /// Payment lines, legacy sales → one USD cash line.
  List<PaymentLine> get lines => salePayments(payments, receivedUsd);

  Sale copyWith({
    String? date,
    int? karat,
    double? price,
    double? weight,
    double? receivedUsd,
    double? fee,
    String? note,
    String? Function()? customerId,
    double? debtUsd,
    List<PaymentLine>? payments,
    double? Function()? rate,
    DateTime? updatedAt,
    DateTime? Function()? deletedAt,
    DateTime? Function()? returnedAt,
  }) => Sale(
    id: id,
    date: date ?? this.date,
    karat: karat ?? this.karat,
    price: price ?? this.price,
    weight: weight ?? this.weight,
    receivedUsd: receivedUsd ?? this.receivedUsd,
    fee: fee ?? this.fee,
    note: note ?? this.note,
    customerId: customerId != null ? customerId() : this.customerId,
    debtUsd: debtUsd ?? this.debtUsd,
    payments: payments ?? this.payments,
    rate: rate != null ? rate() : this.rate,
    createdBy: createdBy,
    createdByEmail: createdByEmail,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt != null ? deletedAt() : this.deletedAt,
    returnedAt: returnedAt != null ? returnedAt() : this.returnedAt,
    exchangeId: exchangeId,
  );

  /// Row of `sales` (snake_case, without payments).
  Map<String, Object?> toRow(String shopId) => {
    'id': id,
    'shop_id': shopId,
    'date': date,
    'karat': karat,
    'price': price,
    'weight': weight,
    'received_usd': receivedUsd,
    'fee': fee,
    'note': note,
    'customer_id': customerId,
    'debt_usd': debtUsd,
    if (deletedAt != null) 'deleted_at': deletedAt!.toUtc().toIso8601String(),
    'returned_at': returnedAt?.toUtc().toIso8601String(),
    'exchange_id': exchangeId,
  };

  /// Rows of `sale_payments`.
  List<Map<String, Object?>> paymentRows(String shopId) => [
    for (final l in payments)
      {
        'shop_id': shopId,
        'sale_id': id,
        'method': l.isChange ? 'cash' : l.method.key,
        'currency': l.currency.code,
        'amount': l.amount,
        'rate': l.perUsd ?? rate,
        'is_change': l.isChange,
      },
  ];

  factory Sale.fromRow(Map<String, Object?> r, [List<Map<String, Object?>> payRows = const []]) {
    double? rate;
    final lines = <PaymentLine>[];
    for (final p in payRows) {
      final currency = Currency.fromCode(p['currency'] as String);
      if (!currency.ownRate) rate ??= numOrNull(p['rate']);
      lines.add(
        PaymentLine(
          method: p['is_change'] == true ? PayMethod.change : PayMethod.fromKey(p['method'] as String),
          currency: currency,
          amount: numOr0(p['amount']),
          perUsd: currency.ownRate ? numOrNull(p['rate']) : null,
        ),
      );
    }
    return Sale(
      id: r['id'] as String,
      date: (r['date'] as String).substring(0, 10),
      karat: (r['karat'] as num).toInt(),
      price: numOr0(r['price']),
      weight: numOr0(r['weight']),
      receivedUsd: numOr0(r['received_usd']),
      fee: numOr0(r['fee']),
      note: (r['note'] as String?) ?? '',
      customerId: r['customer_id'] as String?,
      debtUsd: numOr0(r['debt_usd']),
      payments: lines,
      rate: rate ?? numOrNull(r['rate']),
      createdBy: r['created_by'] as String?,
      createdByEmail: r['created_by_email'] as String?,
      createdAt: dtOrNull(r['created_at']),
      updatedAt: dtOrNull(r['updated_at']),
      deletedAt: dtOrNull(r['deleted_at']),
      returnedAt: dtOrNull(r['returned_at']),
      exchangeId: r['exchange_id'] as String?,
    );
  }

  /// Self-contained JSON (local cache / sync queue).
  Map<String, Object?> toJson() => {
    ...toRow(''),
    'payments': [for (final l in payments) l.toJson()],
    'rate': rate,
    'created_by': createdBy,
    'created_by_email': createdByEmail,
    'created_at': createdAt?.toUtc().toIso8601String(),
    'updated_at': updatedAt?.toUtc().toIso8601String(),
    'deleted_at': deletedAt?.toUtc().toIso8601String(),
  }..remove('shop_id');

  factory Sale.fromJson(Map<String, Object?> j) => Sale.fromRow(j).copyWith(
    payments: [
      for (final p in (j['payments'] as List? ?? const [])) PaymentLine.fromJson((p as Map).cast<String, Object?>()),
    ],
    rate: () => numOrNull(j['rate']),
  );
}

/// One purchase of gold from a customer (table `purchases`).
class Purchase {
  const Purchase({
    required this.id,
    required this.date,
    required this.karat,
    required this.price,
    required this.weight,
    required this.total,
    this.note = '',
    this.customerId,
    this.exchangeId,
    this.paidBy,
    this.createdBy,
    this.createdAt,
    this.updatedAt,
    this.deletedAt,
  });

  factory Purchase.create({
    required String date,
    required int karat,
    required double price,
    required double weight,
    double? total,
    String note = '',
    String? customerId,
    String? exchangeId,
    PaidBy? paidBy,
  }) => Purchase(
    id: newId(),
    date: date,
    karat: karat,
    price: price,
    weight: weight,
    total: total ?? purchaseTotal(price, weight),
    note: note,
    customerId: customerId,
    exchangeId: exchangeId,
    paidBy: paidBy,
  );

  final String id;
  final String date;
  final int karat;

  /// USD per gram paid.
  final double price;
  final double weight;

  /// USD paid in total.
  final double total;
  final String note;

  /// Customer the gold came from (exchanges, customer page).
  final String? customerId;

  /// Exchange (تبديل) this intake belongs to.
  final String? exchangeId;

  /// Drawer the money came out of (null = cash).
  final PaidBy? paidBy;
  final String? createdBy;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? deletedAt;

  PurchaseInput get input => PurchaseInput(date: date, price: price, weight: weight, total: total);

  Purchase copyWith({
    String? date,
    int? karat,
    double? price,
    double? weight,
    double? total,
    String? note,
    String? Function()? customerId,
    PaidBy? paidBy,
    DateTime? Function()? deletedAt,
  }) =>
      Purchase(
        id: id,
        date: date ?? this.date,
        karat: karat ?? this.karat,
        price: price ?? this.price,
        weight: weight ?? this.weight,
        total: total ?? this.total,
        note: note ?? this.note,
        customerId: customerId != null ? customerId() : this.customerId,
        exchangeId: exchangeId,
        paidBy: paidBy ?? this.paidBy,
        createdBy: createdBy,
        createdAt: createdAt,
        updatedAt: updatedAt,
        deletedAt: deletedAt != null ? deletedAt() : this.deletedAt,
      );

  Map<String, Object?> toRow(String shopId) => {
    'id': id,
    'shop_id': shopId,
    'date': date,
    'karat': karat,
    'price': price,
    'weight': weight,
    'total': total,
    'note': note,
    'customer_id': customerId,
    'exchange_id': exchangeId,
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

  factory Purchase.fromRow(Map<String, Object?> r) => Purchase(
    id: r['id'] as String,
    date: (r['date'] as String).substring(0, 10),
    karat: (r['karat'] as num).toInt(),
    price: numOr0(r['price']),
    weight: numOr0(r['weight']),
    total: numOr0(r['total']),
    note: (r['note'] as String?) ?? '',
    customerId: r['customer_id'] as String?,
    exchangeId: r['exchange_id'] as String?,
    paidBy: PaidBy.fromRow(r),
    createdBy: r['created_by'] as String?,
    createdAt: dtOrNull(r['created_at']),
    updatedAt: dtOrNull(r['updated_at']),
    deletedAt: dtOrNull(r['deleted_at']),
  );
  factory Purchase.fromJson(Map<String, Object?> j) => Purchase.fromRow(j);
}
