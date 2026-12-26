/// Pure logic of «المعروضات»: price of a piece and search.
library;

import 'package:gold_shop_app/data/contracts.dart';

/// Price of the piece now, USD: weight × (gram price of its karat + making
/// charge). Null while the gold price is unknown.
double? pieceTotalUsd(ShopPiece p, PricesState? prices, Side pick) {
  final gram = prices?.usdPerGram(p.karat, pick);
  if (gram == null || !(gram > 0)) return null;
  return p.weight * (gram + p.makingUsd);
}

/// Same letters however they are typed (أ/إ/آ → ا, ة → ه, ى → ي, no marks).
String normalizeAr(String s) => normDigits(s)
    .toLowerCase()
    .replaceAll(RegExp('[\u064B-\u0652\u0640]'), '')
    .replaceAll(RegExp('[أإآ]'), 'ا')
    .replaceAll('ة', 'ه')
    .replaceAll('ى', 'ي')
    .trim();

/// Pieces matching every word of [query] (name, kind, number, tag
/// code, karat or weight), of [category] when given.
List<ShopPiece> matchPieces(List<ShopPiece> all, String query, {PieceCategory? category}) {
  final words = normalizeAr(query).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  bool hit(ShopPiece p) {
    final text = normalizeAr('${p.name} ${p.category.labelAr} ${p.category.singularAr}${Terms.english ? Terms.inArabic(() => ' ${p.category.labelAr} ${p.category.singularAr}') : ''}');
    final numbers = ['${p.number}', '${p.karat}', f2(p.weight), if (p.barcode != null) normalizeAr(p.barcode!)];
    return words.every((w) => text.contains(w) || numbers.any((n) => n.startsWith(w)));
  }

  return [
    for (final p in all)
      if ((category == null || p.category == category) && hit(p)) p,
  ];
}
