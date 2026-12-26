/// «المسودات» (Saudi shops and the showcase): sales typed but not issued yet.
///
/// A draft is only the raw text of the sale form. It is not a [Sale], so it
/// never reaches the totals, reports, stock or customer debts until it is
/// turned into an invoice. A real shop keeps it on its server (`sale_drafts`);
/// the showcase keeps it in memory, like everything else there.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/showcase.dart';

import 'sale_form_logic.dart';

class SaleDraft {
  const SaleDraft({
    required this.id,
    required this.savedAt,
    required this.date,
    required this.dateAuto,
    required this.karat,
    required this.priceText,
    required this.priceAuto,
    required this.weightText,
    required this.rateText,
    required this.feeText,
    required this.feeUsd,
    required this.note,
    required this.owedText,
    required this.customerId,
    required this.lines,
    required this.pieces,
    this.totalText = '',
    this.totalAuto = true,
    this.eurText = '',
    this.unit = 1,
    this.shown = const [],
    this.picked,
  });

  final String id;
  final DateTime savedAt;
  final String date;

  /// The date was never picked by hand: reopening moves it to today.
  final bool dateAuto;
  final int karat;
  final String priceText;

  /// The price was never typed by hand: reopening takes today's price.
  final bool priceAuto;
  final String weightText, rateText, feeText;
  final bool feeUsd;

  /// The agreed total (and whether it just follows the pieces) and euro rate.
  final String totalText;
  final bool totalAuto;
  final String eurText;

  /// Display units per USD the money texts were typed in.
  final double unit;
  final String note, owedText;
  final String? customerId;
  final List<PayLineDraft> lines;

  /// Pieces already added to the basket (the fields hold one more, or none).
  final List<BasketPiece> pieces;

  /// Displayed piece («المعروضات») behind each of [pieces] and behind the
  /// fields, so issuing the draft still takes them off the display.
  final List<ShopPiece?> shown;
  final ShopPiece? picked;

  /// Enough typed to be worth keeping (a price alone is filled by the app).
  bool get hasContent =>
      weightText.trim().isNotEmpty ||
      note.trim().isNotEmpty ||
      customerId != null ||
      pieces.isNotEmpty ||
      lines.any((l) => l.amountText.trim().isNotEmpty);

  double? get _fieldWeight {
    final w = parseNum(weightText);
    return w.isFinite && w > 0 ? w : null;
  }

  int get pieceCount => pieces.length + (_fieldWeight == null ? 0 : 1);

  double get totalWeight => pieces.fold<double>(0, (a, p) => a + p.weight) + (_fieldWeight ?? 0);

  /// Gold value in USD (grams × price) of everything entered so far.
  double get goldValue {
    final p = parseNum(priceText) / unit;
    final field = _fieldWeight != null && p.isFinite && p > 0 ? _fieldWeight! * p : 0.0;
    return pieces.fold<double>(0, (a, x) => a + x.weight * x.price) + field;
  }

  String get title {
    final names = [for (final p in pieces) p.note, note].map((s) => s.trim()).where((s) => s.isNotEmpty);
    return names.isEmpty ? tr('مسودة') : names.join(tr('، '));
  }

  static Map<String, Object?>? _pieceJson(ShopPiece? p) => p?.toJson();
  static ShopPiece? _pieceFrom(Object? j) => j is Map ? ShopPiece.fromRow(j.cast()) : null;

  DraftRow toRow() => DraftRow(id: id, savedAt: savedAt, data: {
    'date': date,
    'date_auto': dateAuto,
    'karat': karat,
    'price': priceText,
    'price_auto': priceAuto,
    'weight': weightText,
    'rate': rateText,
    'fee': feeText,
    'fee_usd': feeUsd,
    'note': note,
    'owed': owedText,
    'customer_id': customerId,
    'total': totalText,
    'total_auto': totalAuto,
    'eur': eurText,
    'unit': unit,
    'lines': [for (final l in lines) {'method': l.method.name, 'currency': l.currency.name, 'amount': l.amountText}],
    'pieces': [for (final p in pieces) {'karat': p.karat, 'price': p.price, 'weight': p.weight, 'fee': p.fee, 'note': p.note}],
    'shown': [for (final p in shown) _pieceJson(p)],
    'picked': _pieceJson(picked),
  });

  /// Tolerant: a field an older or newer app did not write takes its default.
  factory SaleDraft.fromRow(DraftRow r) {
    final d = r.data;
    String text(String k) => (d[k] as String?) ?? '';
    List<Map<String, Object?>> list(String k) => [for (final x in (d[k] as List?) ?? const []) if (x is Map) x.cast<String, Object?>()];
    return SaleDraft(
      id: r.id,
      savedAt: r.savedAt,
      date: d['date'] as String? ?? isoDate(r.savedAt),
      dateAuto: d['date_auto'] as bool? ?? true,
      karat: (d['karat'] as num?)?.toInt() ?? 21,
      priceText: text('price'),
      priceAuto: d['price_auto'] as bool? ?? true,
      weightText: text('weight'),
      rateText: text('rate'),
      feeText: text('fee'),
      feeUsd: d['fee_usd'] as bool? ?? false,
      note: text('note'),
      owedText: text('owed'),
      customerId: d['customer_id'] as String?,
      totalText: text('total'),
      totalAuto: d['total_auto'] as bool? ?? true,
      eurText: text('eur'),
      unit: (d['unit'] as num?)?.toDouble() ?? 1,
      lines: [
        for (final l in list('lines'))
          PayLineDraft(
            method: PayMethod.values.firstWhere((m) => m.name == l['method'], orElse: () => PayMethod.cash),
            currency: Currency.values.firstWhere((c) => c.name == l['currency'], orElse: () => Currency.usd),
            amountText: (l['amount'] as String?) ?? '',
          ),
      ],
      pieces: [
        for (final p in list('pieces'))
          BasketPiece(karat: (p['karat'] as num).toInt(), price: numOr0(p['price']), weight: numOr0(p['weight']), fee: numOr0(p['fee']), note: (p['note'] as String?) ?? ''),
      ],
      shown: [for (final p in (d['shown'] as List?) ?? const []) _pieceFrom(p)],
      picked: _pieceFrom(d['picked']),
    );
  }
}

/// Newest first. Emptied when the showcase opens or closes; in a real shop it
/// follows what is saved on the device and the server.
class SaleDraftsNotifier extends Notifier<List<SaleDraft>> {
  SaleDraftsRepository? _repo;

  @override
  List<SaleDraft> build() {
    _repo = ref.watch(dataBackendProvider).drafts;
    final sub = _repo?.watchDrafts().listen((rows) => state = [for (final r in rows) SaleDraft.fromRow(r)]);
    ref.onDispose(() => unawaited(sub?.cancel()));
    return const [];
  }

  /// False once the showcase that held the list is closed.
  bool get alive => ref.mounted;

  /// Adds [d], or replaces the draft with the same id. Throws
  /// [DataException] when the shop may not save now.
  Future<void> save(SaleDraft d) async {
    await _repo?.save(d.toRow());
    if (ref.mounted) state = [d, ...state.where((x) => x.id != d.id)];
  }

  Future<void> remove(String id) async {
    await _repo?.delete(id);
    if (ref.mounted) state = [...state.where((x) => x.id != id)];
  }
}

final saleDraftsProvider = NotifierProvider<SaleDraftsNotifier, List<SaleDraft>>(SaleDraftsNotifier.new);

/// Drafts exist in Saudi shops (once the server opened them) and the showcase.
final draftsEnabledProvider = Provider<bool>((ref) => ref.watch(saudiModeProvider) && ref.watch(featureOpenProvider(Features.saleDrafts)));
