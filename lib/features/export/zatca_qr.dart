/// Saudi simplified e-invoice QR (ZATCA phase 1): TLV fields, base64.
///
/// Tags: 1 seller name, 2 VAT number, 3 time (ISO 8601), 4 total with VAT,
/// 5 VAT amount. Only «حساب العرض» uses it for now (sample seller).
library;

import 'dart:convert';

/// Saudi VAT rate (15 %), included in the sale total.
const saudiVat = 0.15;

class ZatcaSeller {
  const ZatcaSeller({required this.name, required this.vatNumber});
  final String name;
  final String vatNumber;

  /// Sample seller of the showcase (not a real VAT number).
  static const showcase = ZatcaSeller(name: 'دار ذهب', vatNumber: '300000000000003');
}

/// VAT part of a VAT-inclusive [total].
double vatOf(double total) => total - total / (1 + saudiVat);

String zatcaQr({required ZatcaSeller seller, required DateTime at, required double total}) {
  final out = <int>[];
  void tlv(int tag, String v) {
    final b = utf8.encode(v);
    out
      ..add(tag)
      ..add(b.length)
      ..addAll(b);
  }

  tlv(1, seller.name);
  tlv(2, seller.vatNumber);
  tlv(3, '${at.toUtc().toIso8601String().split('.').first}Z');
  tlv(4, total.toStringAsFixed(2));
  tlv(5, vatOf(total).toStringAsFixed(2));
  return base64.encode(out);
}
