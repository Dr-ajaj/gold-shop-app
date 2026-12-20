import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/features/export/zatca_qr.dart';

void main() {
  test('TLV fields decode back to seller, VAT no, time, total and VAT', () {
    final b64 = zatcaQr(seller: ZatcaSeller.showcase, at: DateTime.utc(2026, 12, 20, 9, 30), total: 1150);
    final bytes = base64.decode(b64);
    final out = <int, String>{};
    for (var i = 0; i < bytes.length;) {
      final tag = bytes[i], len = bytes[i + 1];
      out[tag] = utf8.decode(bytes.sublist(i + 2, i + 2 + len));
      i += 2 + len;
    }
    expect(out[1], ZatcaSeller.showcase.name);
    expect(out[2], '300000000000003');
    expect(out[3], '2026-12-20T09:30:00Z');
    expect(out[4], '1150.00');
    expect(out[5], '150.00');
  });
}
