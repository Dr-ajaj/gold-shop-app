/// «المسودات» of the showcase (Saudi sample): sales typed but not issued yet.
///
/// A draft is only the raw text of the sale form. It is not a [Sale], so it
/// never reaches the totals, reports, stock or customer debts until it is
/// turned into an invoice. Kept in memory, like everything else in the
/// showcase; there is no table for it on any shop's server.
library;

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
    return names.isEmpty ? 'مسودة' : names.join('، ');
  }
}

/// Newest first. Emptied when the showcase opens or closes.
class SaleDraftsNotifier extends Notifier<List<SaleDraft>> {
  @override
  List<SaleDraft> build() {
    ref.watch(dataBackendProvider);
    return const [];
  }

  /// False once the showcase that held the list is closed.
  bool get alive => ref.mounted;

  /// Adds [d], or replaces the draft with the same id.
  void save(SaleDraft d) => state = [d, ...state.where((x) => x.id != d.id)];

  void remove(String id) => state = [...state.where((x) => x.id != id)];
}

final saleDraftsProvider = NotifierProvider<SaleDraftsNotifier, List<SaleDraft>>(SaleDraftsNotifier.new);

/// Drafts exist only in the showcase; real shops do not have them.
final draftsEnabledProvider = Provider<bool>((ref) => ref.watch(isShowcaseProvider));
