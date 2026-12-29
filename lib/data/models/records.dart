import 'package:gold_core/gold_core.dart';

import 'common.dart';
import 'paid_by.dart';
import 'sale.dart';
import 'settings.dart' show DisplayCurrency;

/// A customer (table `customers`).
class Customer {
  const Customer({required this.id, required this.name, this.phone = '', this.notes = '', this.createdAt});

  factory Customer.create({required String name, String phone = '', String notes = ''}) =>
      Customer(id: newId(), name: name, phone: phone, notes: notes);

  final String id;
  final String name;
  final String phone;
  final String notes;
  final DateTime? createdAt;

  Customer copyWith({String? name, String? phone, String? notes}) =>
      Customer(id: id, name: name ?? this.name, phone: phone ?? this.phone, notes: notes ?? this.notes, createdAt: createdAt);

  Map<String, Object?> toRow(String shopId) => {'id': id, 'shop_id': shopId, 'name': name, 'phone': phone, 'notes': notes};
  Map<String, Object?> toJson() =>
      {...toRow(''), 'created_at': createdAt?.toUtc().toIso8601String()}..remove('shop_id');
  factory Customer.fromRow(Map<String, Object?> r) => Customer(
    id: r['id'] as String,
    name: r['name'] as String,
    phone: (r['phone'] as String?) ?? '',
    notes: (r['notes'] as String?) ?? '',
    createdAt: dtOrNull(r['created_at']),
  );
  factory Customer.fromJson(Map<String, Object?> j) => Customer.fromRow(j);
}

/// A debt not tied to a sale (table `customer_debts`).
class CustomerDebt {
  const CustomerDebt({required this.id, required this.customerId, required this.date, required this.amountUsd, this.note = '', this.createdAt});

  factory CustomerDebt.create({required String customerId, required String date, required double amountUsd, String note = ''}) =>
      CustomerDebt(id: newId(), customerId: customerId, date: date, amountUsd: amountUsd, note: note);

  final String id;
  final String customerId;
  final String date;
  final double amountUsd;
  final String note;
  final DateTime? createdAt;

  Map<String, Object?> toRow(String shopId) =>
      {'id': id, 'shop_id': shopId, 'customer_id': customerId, 'date': date, 'amount_usd': amountUsd, 'note': note};
  Map<String, Object?> toJson() =>
      {...toRow(''), 'created_at': createdAt?.toUtc().toIso8601String()}..remove('shop_id');
  factory CustomerDebt.fromRow(Map<String, Object?> r) => CustomerDebt(
    id: r['id'] as String,
    customerId: r['customer_id'] as String,
    date: (r['date'] as String).substring(0, 10),
    amountUsd: numOr0(r['amount_usd']),
    note: (r['note'] as String?) ?? '',
    createdAt: dtOrNull(r['created_at']),
  );
  factory CustomerDebt.fromJson(Map<String, Object?> j) => CustomerDebt.fromRow(j);
}

/// Money paid back against a customer's debt (table `debt_payments`).
///
/// Like a sale payment line it has a [method] (cash / Sham Cash / card) and a
/// [currency]. [amount] is in that currency; other currencies are converted at [rate] (units per USD; new
/// SYP per USD, the Telegram rate at that moment) into [amountUsd], the value
/// that reduces the debt.
class DebtPayment {
  const DebtPayment({
    required this.id,
    required this.customerId,
    required this.amountUsd,
    required this.paidAt,
    this.saleId,
    this.debtId,
    this.note = '',
    this.method = PayMethod.cash,
    this.currency = Currency.usd,
    double? amount,
    this.rate,
  }) : amount = amount ?? amountUsd;

  factory DebtPayment.create({
    required String customerId,
    required double amount,
    PayMethod method = PayMethod.cash,
    Currency currency = Currency.usd,
    double? rate,
    String? saleId,
    String? debtId,
    String note = '',
    DateTime? paidAt,
  }) => DebtPayment(
    id: newId(),
    customerId: customerId,
    amountUsd: currency == Currency.usd ? amount : amount / (rate ?? 1),
    amount: amount,
    method: method,
    currency: currency,
    rate: currency == Currency.usd ? null : rate,
    saleId: saleId,
    debtId: debtId,
    note: note,
    paidAt: paidAt ?? DateTime.now(),
  );

  final String id;
  final String customerId;
  final String? saleId;
  final String? debtId;
  final double amountUsd;
  final PayMethod method;
  final Currency currency;

  /// In [currency].
  final double amount;
  final double? rate;
  final DateTime paidAt;
  final String note;

  Map<String, Object?> toRow(String shopId) => {
    'id': id,
    'shop_id': shopId,
    'customer_id': customerId,
    'sale_id': saleId,
    'debt_id': debtId,
    'amount_usd': amountUsd,
    'method': method.key,
    'currency': currency.code,
    'amount': amount,
    'rate': rate,
    'paid_at': paidAt.toUtc().toIso8601String(),
    'note': note,
  };
  Map<String, Object?> toJson() => toRow('')..remove('shop_id');
  factory DebtPayment.fromRow(Map<String, Object?> r) => DebtPayment(
    id: r['id'] as String,
    customerId: r['customer_id'] as String,
    saleId: r['sale_id'] as String?,
    debtId: r['debt_id'] as String?,
    amountUsd: numOr0(r['amount_usd']),
    method: r['method'] == null ? PayMethod.cash : PayMethod.fromKey(r['method'] as String),
    currency: Currency.fromCode((r['currency'] as String?) ?? 'USD'),
    amount: numOrNull(r['amount']),
    rate: numOrNull(r['rate']),
    paidAt: dtOrNull(r['paid_at']) ?? DateTime.fromMillisecondsSinceEpoch(0),
    note: (r['note'] as String?) ?? '',
  );
  factory DebtPayment.fromJson(Map<String, Object?> j) => DebtPayment.fromRow(j);
}

/// A debt as shown on the customer page: either one sale with `debtUsd > 0`
/// or a standalone [CustomerDebt], and what was paid against it (derived; not
/// a table).
class Debt {
  const Debt({this.sale, this.standalone, required this.paidUsd}) : assert((sale == null) != (standalone == null));
  final Sale? sale;
  final CustomerDebt? standalone;
  final double paidUsd;

  /// Null for a standalone debt.
  String? get saleId => sale?.id;

  /// Null for a debt that comes from a sale.
  String? get debtId => standalone?.id;

  /// Unique key of either kind.
  String get key => sale?.id ?? standalone!.id;
  bool get isStandalone => standalone != null;
  String get date => sale?.date ?? standalone!.date;
  String get note => sale?.note ?? standalone!.note;
  double get amountUsd => sale?.debtUsd ?? standalone!.amountUsd;
  double get remainingUsd => (amountUsd - paidUsd).clamp(0, double.infinity).toDouble();
  bool get isPaid => remainingUsd <= 0.000001;
}

/// Customer + running balance.
class CustomerBalance {
  const CustomerBalance({required this.customer, required this.debtUsd, required this.paidUsd, required this.salesCount});
  final Customer customer;

  /// Sum of `debtUsd` over the customer's (non deleted) sales.
  final double debtUsd;

  /// Sum of debt payments.
  final double paidUsd;
  final int salesCount;
  double get balanceUsd => debtUsd - paidUsd;
}

/// Shop expense (table `expenses`).
class Expense {
  const Expense({required this.id, required this.date, required this.category, required this.amountUsd, this.note = '', this.paidBy, this.createdAt});

  factory Expense.create({required String date, required String category, required double amountUsd, String note = '', PaidBy? paidBy}) =>
      Expense(id: newId(), date: date, category: category, amountUsd: amountUsd, note: note, paidBy: paidBy);

  static const defaultCategories = ['إيجار', 'كهرباء', 'رواتب', 'أخرى'];

  final String id;
  final String date;
  final String category;
  final double amountUsd;
  final String note;

  /// Drawer the money came out of (null = cash).
  final PaidBy? paidBy;
  final DateTime? createdAt;

  Expense copyWith({String? date, String? category, double? amountUsd, String? note, PaidBy? paidBy}) => Expense(
    id: id,
    date: date ?? this.date,
    category: category ?? this.category,
    amountUsd: amountUsd ?? this.amountUsd,
    note: note ?? this.note,
    paidBy: paidBy ?? this.paidBy,
    createdAt: createdAt,
  );

  Map<String, Object?> toRow(String shopId) =>
      {'id': id, 'shop_id': shopId, 'date': date, 'category': category, 'amount_usd': amountUsd, 'note': note, ...PaidBy.toRow(paidBy)};
  Map<String, Object?> toJson() =>
      {...toRow(''), 'created_at': createdAt?.toUtc().toIso8601String()}..remove('shop_id');
  factory Expense.fromRow(Map<String, Object?> r) => Expense(
    id: r['id'] as String,
    date: (r['date'] as String).substring(0, 10),
    category: r['category'] as String,
    amountUsd: numOr0(r['amount_usd']),
    note: (r['note'] as String?) ?? '',
    paidBy: PaidBy.fromRow(r),
    createdAt: dtOrNull(r['created_at']),
  );
  factory Expense.fromJson(Map<String, Object?> j) => Expense.fromRow(j);
}

/// End-of-day cash count (table `cash_closes`). Keys of [expected]/[counted]
/// are drawer buckets, e.g. `usd_cash`, `syp_cash`, `shamcash`, `card`.
class CashClose {
  const CashClose({
    required this.id,
    required this.date,
    required this.expected,
    required this.counted,
    this.note = '',
    this.closedBy,
    this.createdAt,
  });

  factory CashClose.create({
    required String date,
    required Map<String, double> expected,
    required Map<String, double> counted,
    String note = '',
  }) => CashClose(id: newId(), date: date, expected: expected, counted: counted, note: note);

  final String id;
  final String date;
  final Map<String, double> expected;
  final Map<String, double> counted;
  final String note;
  final String? closedBy;
  final DateTime? createdAt;

  /// counted − expected per bucket.
  Map<String, double> get diff => {
    for (final k in {...expected.keys, ...counted.keys}) k: (counted[k] ?? 0) - (expected[k] ?? 0),
  };

  Map<String, Object?> toRow(String shopId) =>
      {'id': id, 'shop_id': shopId, 'date': date, 'expected': expected, 'counted': counted, 'note': note};
  Map<String, Object?> toJson() => {
    ...toRow(''),
    'closed_by': closedBy,
    'created_at': createdAt?.toUtc().toIso8601String(),
  }..remove('shop_id');
  static Map<String, double> _m(Object? v) =>
      {for (final e in ((v as Map?) ?? const {}).entries) '${e.key}': numOr0(e.value)};
  factory CashClose.fromRow(Map<String, Object?> r) => CashClose(
    id: r['id'] as String,
    date: (r['date'] as String).substring(0, 10),
    expected: _m(r['expected']),
    counted: _m(r['counted']),
    note: (r['note'] as String?) ?? '',
    closedBy: r['closed_by'] as String?,
    createdAt: dtOrNull(r['created_at']),
  );
  factory CashClose.fromJson(Map<String, Object?> j) => CashClose.fromRow(j);
}

/// Member roles (table `members.role`).
enum Role {
  owner('owner', 'المالك'),
  manager('manager', 'مدير'),
  sales('sales', 'تسجيل مبيعات فقط'),
  viewer('viewer', 'مشاهدة التقارير');

  const Role(this.key, this._labelAr);
  final String key;
  final String _labelAr;
  String get labelAr => tr(_labelAr);

  static Role fromKey(String k) => Role.values.firstWhere((r) => r.key == k, orElse: () => Role.viewer);
}

/// A team member (table `members`).
class Member {
  const Member({
    required this.id,
    required this.email,
    required this.role,
    this.userId,
    this.displayName = '',
    this.active = true,
    this.createdAt,
    this.blockedByDeveloper = false,
    this.blockedReason = '',
    this.blockedAt,
    this.addedBy,
    this.accessUntil,
  });

  final String id;
  final String email;
  final Role role;

  /// Blocked by the developer: cannot sign in, the owner cannot undo it.
  final bool blockedByDeveloper;
  final String blockedReason;
  final DateTime? blockedAt;

  /// User id of whoever added the row.
  final String? addedBy;

  /// Owner-set last day `yyyy-MM-dd` (inclusive) of access; null = open.
  final String? accessUntil;

  /// Access ran out before [today] (`yyyy-MM-dd`).
  bool expiredOn(String today) => accessUntil != null && accessUntil!.compareTo(today) < 0;

  /// Null until the invited person signs in for the first time.
  final String? userId;
  final String displayName;
  final bool active;
  final DateTime? createdAt;

  bool get pending => userId == null;

  /// Name if known, else the part of the e-mail before `@`.
  String get label => displayName.isNotEmpty ? displayName : email.split('@').first;

  Member copyWith({Role? role, bool? active, String? displayName, String? Function()? accessUntil}) => Member(
    id: id,
    email: email,
    role: role ?? this.role,
    userId: userId,
    displayName: displayName ?? this.displayName,
    active: active ?? this.active,
    createdAt: createdAt,
    blockedByDeveloper: blockedByDeveloper,
    blockedReason: blockedReason,
    blockedAt: blockedAt,
    addedBy: addedBy,
    accessUntil: accessUntil != null ? accessUntil() : this.accessUntil,
  );

  factory Member.fromRow(Map<String, Object?> r) => Member(
    id: r['id'] as String,
    email: r['email'] as String,
    role: Role.fromKey(r['role'] as String),
    userId: r['user_id'] as String?,
    displayName: (r['display_name'] as String?) ?? '',
    active: (r['active'] as bool?) ?? true,
    createdAt: dtOrNull(r['created_at']),
    blockedByDeveloper: (r['blocked_by_developer'] as bool?) ?? false,
    blockedReason: (r['blocked_reason'] as String?) ?? '',
    blockedAt: dtOrNull(r['blocked_at']),
    addedBy: r['added_by'] as String?,
    accessUntil: (r['access_until'] as String?)?.substring(0, 10),
  );
  Map<String, Object?> toJson() => {
    'id': id,
    'email': email,
    'role': role.key,
    'user_id': userId,
    'display_name': displayName,
    'active': active,
    'created_at': createdAt?.toUtc().toIso8601String(),
    'blocked_by_developer': blockedByDeveloper,
    'blocked_reason': blockedReason,
    'blocked_at': blockedAt?.toUtc().toIso8601String(),
    'added_by': addedBy,
    'access_until': accessUntil,
  };
}

enum ActivityAction {
  add('add', 'إضافة'),
  edit('edit', 'تعديل'),
  delete('delete', 'حذف'),
  login('login', 'دخول'),
  logout('logout', 'خروج');

  const ActivityAction(this.key, this._labelAr);
  final String key;
  final String _labelAr;
  String get labelAr => tr(_labelAr);
  static ActivityAction fromKey(String k) =>
      ActivityAction.values.firstWhere((a) => a.key == k || (k == 'del' && a == ActivityAction.delete), orElse: () => ActivityAction.edit);
}

/// One row of the activity log (table `activity_log`, written by triggers).
class ActivityEntry {
  const ActivityEntry({
    required this.id,
    required this.at,
    required this.action,
    this.userId,
    this.email,
    this.who = '',
    this.entity,
    this.entityId,
    this.details = const {},
    this.summary = '',
  });

  final String id;
  final DateTime at;
  final ActivityAction action;
  final String? userId;
  final String? email;

  /// Display name of the actor (member name or e-mail).
  final String who;

  /// Table name: `sales`, `purchases`, `customers`, `expenses`, `members`…
  final String? entity;
  final String? entityId;
  final Map<String, Object?> details;

  /// Human text, e.g. «بيع: عقد · 5.20 غ · 650 $».
  final String summary;

  factory ActivityEntry.fromRow(Map<String, Object?> r) => ActivityEntry(
    id: r['id'] as String,
    at: dtOrNull(r['at']) ?? DateTime.fromMillisecondsSinceEpoch(0),
    action: ActivityAction.fromKey(r['action'] as String),
    userId: r['user_id'] as String?,
    email: r['email'] as String?,
    who: (r['email'] as String?)?.split('@').first ?? (r['entity'] == 'support_access' ? tr('الدعم الفني') : '—'),
    entity: r['entity'] as String?,
    entityId: r['entity_id'] as String?,
    details: ((r['details'] as Map?) ?? const {}).cast<String, Object?>(),
    summary: activitySummary(r['entity'] as String?, ((r['details'] as Map?) ?? const {}).cast<String, Object?>()),
  );
}

/// v199 «دخول الدعم» steps in سجل النشاط.
String supportStepAr(String? step) => switch (step) {
  'requested' => tr('طلب الدخول لإجراء تعديل'),
  'approved' => tr('وافق على دخول الدعم الفني'),
  'rejected' => tr('رفض دخول الدعم الفني'),
  'expired' => tr('انتهت مهلة طلب الدعم بلا رد'),
  'ended_cancelled' => tr('ألغى طلب الدخول'),
  'ended_idle' => tr('انتهت جلسة الدعم بلا استخدام'),
  _ => tr('انتهت جلسة الدعم وعاد التطبيق للعمل'),
};

/// Arabic one-liner from a trigger's `details` jsonb.
String activitySummary(String? entity, Map<String, Object?> d) {
  final row = ((d['new'] ?? d['old']) as Map?)?.cast<String, Object?>();
  String n(Object? v) => (numOrNull(v) ?? 0).toStringAsFixed(2);
  // Saved amounts are dollars; a Saudi shop reads riyals.
  String money(Object? v) =>
      Terms.saudi ? '${n((numOrNull(v) ?? 0) * DisplayCurrency.sar.defaultRate)} ${DisplayCurrency.sar.symbol}' : '${n(v)} \$';
  switch (entity) {
    case 'sales':
      if (row == null) return tr('بيع: تعديل');
      final note = (row['note'] as String?)?.isNotEmpty == true ? row['note'] : tr('قطعة');
      return tx('بيع: $note · ${n(row['weight'])} غ · ${money(row['received_usd'])}', tr('بيع: {0} · {1} جم · {2}', [note, n(row['weight']), money(row['received_usd'])]));
    case 'purchases':
      if (row == null) return tr('شراء: تعديل');
      return tx('شراء: ${n(row['weight'])} غ عيار ${row['karat']} · ${money(row['price'])}/غ', tr('شراء: {0} جم عيار {1} · {2}/جم', [n(row['weight']), row['karat'], money(row['price'])]));
    case 'expenses':
      if (row == null) return tr('مصروف: تعديل');
      return tr('مصروف: {0} · {1}', [row['category'], money(row['amount_usd'])]);
    case 'customers':
      return tx('زبون: ${row?['name'] ?? 'تعديل'}', tr('عميل: {0}', [row?['name'] ?? tr('تعديل')]));
    case 'members':
      return tr('عضو: {0}{1}', [row?['email'] ?? tr('تعديل'), row?['role'] != null ? ' (${Role.fromKey('${row!['role']}').labelAr})' : '']);
    case 'sale_payments':
      if (row == null) return tr('دفعة بيع: تعديل');
      return tr('دفعة بيع: {0} {1}', [n(row['amount']), row['currency'] == 'USD' ? '\$' : Terms.saudi && row['currency'] == 'SAR' ? DisplayCurrency.sar.symbol : row['currency']]);
    case 'cash_closes':
      return tr('إغلاق الصندوق{0}', [row?['date'] != null ? ': ${row!['date']}' : '']);
    case 'shop_settings':
      return tr('إعدادات المحل');
    case 'stock_opening':
      if (row == null) return tr('مخزون البداية: تعديل');
      return tx('مخزون البداية: عيار ${row['karat']} · ${n(row['grams'])} غ', tr('مخزون البداية: عيار {0} · {1} جم', [row['karat'], n(row['grams'])]));
    case 'display_pieces':
      if (row == null) return tr('المعروضات: تعديل');
      return tr('المعروضات: {0} · {1} جم', [row['name'], n(row['weight'])]);
    case 'support_access':
      return supportStepAr(d['step'] as String?);
    default:
      return (Terms.saudi ? _saudiEntities[entity] : null) ?? entity ?? '';
  }
}

Map<String, String> get _saudiEntities => {
  'customer_debts': tr('مستحقات العملاء'),
  'debt_payments': tr('دفعة من المستحقات'),
  'scrap_purchases': tr('شراء كسر'),
  'workshops': tr('الورش'),
  'workshop_moves': tr('حركة ورشة'),
  'shop_orders': tr('طلبات التفصيل والإصلاح'),
};
