/// Records of the diamond package's tools («كبار العملاء» and «تنبيه السعر»).
library;

import 'dart:math';

import 'package:gold_core/gold_core.dart' show tr;

import 'common.dart';

/// What a customer's yearly day is.
enum OccasionKind {
  birthday('عيد ميلاد'),
  wedding('ذكرى زواج'),
  newborn('مولود جديد'),
  other('مناسبة أخرى');

  const OccasionKind(this._label);
  final String _label;
  String get labelAr => tr(_label);
  static OccasionKind from(Object? v) => values.firstWhere((k) => k.name == v, orElse: () => other);
}

/// A day that comes every year (table `customer_occasions`): a customer's
/// ([customerId]), or the shop's own with a free [name] (v196; [customerId]
/// is then empty).
class Occasion {
  const Occasion({required this.id, required this.customerId, required this.kind, required this.month, required this.day, this.name = '', this.createdAt});
  factory Occasion.create({String customerId = '', required OccasionKind kind, required int month, required int day, String name = ''}) =>
      Occasion(id: newId(), customerId: customerId, kind: kind, month: month, day: day, name: name.trim());

  final String id, customerId;

  /// The name of an occasion of the shop's own («مناسبة أخرى»); '' for a customer's.
  final String name;
  final OccasionKind kind;
  final int month, day;
  final DateTime? createdAt;

  /// Of the shop itself, not of a customer.
  bool get own => customerId.isEmpty;

  /// Days from [today] to the next time it comes (0 = today). 29 February is
  /// kept on 1 March in a common year.
  int daysLeft(DateTime today) {
    final t = DateTime.utc(today.year, today.month, today.day);
    var next = DateTime.utc(t.year, month, day);
    if (next.isBefore(t)) next = DateTime.utc(t.year + 1, month, day);
    return next.difference(t).inDays;
  }

  /// A customer's row is the same as before v196, so an older server keeps it.
  Map<String, Object?> toRow() => {'id': id, 'customer_id': own ? null : customerId, 'kind': kind.name, 'month': month, 'day': day, if (own) 'name': name};
  factory Occasion.fromRow(Map<String, Object?> r) => Occasion(
    id: r['id'] as String,
    customerId: (r['customer_id'] as String?) ?? '',
    name: (r['name'] as String?) ?? '',
    kind: OccasionKind.from(r['kind']),
    month: (r['month'] as num).toInt(),
    day: (r['day'] as num).toInt(),
    createdAt: dtOrNull(r['created_at']),
  );
}

/// A gold price the owner waits for (table `price_targets`).
class PriceTarget {
  const PriceTarget({required this.id, required this.karat, required this.down, required this.usd, this.createdAt, this.hitAt});
  factory PriceTarget.create({required int karat, required bool down, required double usd}) => PriceTarget(id: newId(), karat: karat, down: down, usd: usd);

  final String id;
  final int karat;

  /// Waits for the price to come down to [usd]; false = to rise to it.
  final bool down;

  /// USD per gram.
  final double usd;
  final DateTime? createdAt;

  /// When the price got there; null = still waiting.
  final DateTime? hitAt;

  bool reachedBy(double price) => down ? price <= usd + 1e-9 : price >= usd - 1e-9;

  PriceTarget copyWith({DateTime? hitAt}) => PriceTarget(id: id, karat: karat, down: down, usd: usd, createdAt: createdAt, hitAt: hitAt ?? this.hitAt);
  Map<String, Object?> toRow() => {'id': id, 'karat': karat, 'down': down, 'usd': usd};
  Map<String, Object?> toJson() => {...toRow(), 'created_at': createdAt?.toUtc().toIso8601String(), 'hit_at': hitAt?.toUtc().toIso8601String()};
  factory PriceTarget.fromRow(Map<String, Object?> r) => PriceTarget(
    id: r['id'] as String,
    karat: (r['karat'] as num).toInt(),
    down: r['down'] as bool,
    usd: (r['usd'] as num).toDouble(),
    createdAt: dtOrNull(r['created_at']),
    hitAt: dtOrNull(r['hit_at']),
  );
}

/// A page opened by its link, without signing in (table `show_links`): the
/// shop's screen («المعرض الحي»), or pieces chosen for one customer
/// («الألبوم الخاص»).
/// What a link opens: pieces on the shop's screen, an album, the gold prices.
enum ShowKind { tv, album, prices }

class ShowLink {
  const ShowLink({required this.id, required this.kind, required this.token, this.customerId, this.pieces = const [], this.seconds = 10, this.dark = true, this.design = '', this.createdAt});

  final String id;
  final ShowKind kind;
  bool get album => kind == ShowKind.album;

  /// The end of the link, made here ([newToken]) so it can be sent at once.
  final String token;
  final String? customerId;

  /// Piece ids, in the order they are shown.
  final List<String> pieces;

  /// How long the screen stays on a piece.
  final int seconds;
  /// The price screen's colours: dark, or the shop's own.
  final bool dark;

  /// The price screen's design (see `boardDesigns`); '' = the first one.
  final String design;
  final DateTime? createdAt;

  /// Letters and digits nobody mixes up; short for the shop's screen, where it
  /// may be typed by hand.
  static String newToken(ShowKind kind) {
    const signs = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
    final r = Random.secure();
    return [for (var i = 0; i < (kind == ShowKind.album ? 10 : 6); i++) signs[r.nextInt(signs.length)]].join();
  }

  ShowLink copyWith({List<String>? pieces, int? seconds, bool? dark, String? design}) =>
      ShowLink(id: id, kind: kind, token: token, customerId: customerId, pieces: pieces ?? this.pieces, seconds: seconds ?? this.seconds, dark: dark ?? this.dark, design: design ?? this.design, createdAt: createdAt);
  Map<String, Object?> toRow() => {'id': id, 'kind': kind.name, 'token': token, 'customer_id': customerId, 'pieces': pieces, 'seconds': seconds, 'dark': dark, 'design': design};
  Map<String, Object?> toJson() => {...toRow(), 'created_at': createdAt?.toUtc().toIso8601String()};
  factory ShowLink.fromRow(Map<String, Object?> r) => ShowLink(
    id: r['id'] as String,
    kind: ShowKind.values.firstWhere((k) => k.name == r['kind'], orElse: () => ShowKind.tv),
    dark: r['dark'] as bool? ?? true,
    design: r['design'] as String? ?? '',
    token: r['token'] as String? ?? '',
    customerId: r['customer_id'] as String?,
    pieces: [for (final x in r['pieces'] as List? ?? const []) '$x'],
    seconds: (r['seconds'] as num?)?.toInt() ?? 10,
    createdAt: dtOrNull(r['created_at']),
  );
}
