import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/features/export/file_delivery.dart';

ShopConfig _shop() => ShopConfig.fromJson('dar_dahab', (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>());

void main() {
  test('Dar Dahab message carries the customer name', () {
    final m = _shop().invoiceMessageFor('  أم سامر ')!;
    expect(m, startsWith('السيد/ة أم سامر،\n\nنرفق لكم نسخة من فاتورتكم'));
    expect(m, endsWith('Dar Dahab ✦ دار دهـــب\nيُصاغ فيها الذكريات'));
    expect(m, isNot(contains('{name}')));
  });

  test('no name: the greeting line is left out', () {
    for (final n in [null, '', '   ']) {
      final m = _shop().invoiceMessageFor(n)!;
      expect(m, startsWith('نرفق لكم'));
      expect(m, isNot(contains('السيد')));
    }
  });

  test('chat link keeps the words and is safe inside quotes', () {
    const text = "السيد/ة O'Neil،\n\nشكراً & أهلاً";
    for (final scheme in ['whatsapp', 'https']) {
      final link = WhatsAppDirectDelivery.chatLink(scheme, '963944000000', text);
      expect(link, isNot(contains("'")));
      expect(Uri.parse(link).queryParameters['text'], text);
    }
  });

  test('auto paste script fills every slot and never presses Enter', () {
    final s = WhatsAppDirectDelivery.autoPasteScript(r"C:\Users\O'Neil\a.png", '963944000000', 'مرحبا');
    expect(s, contains(r"FromFile('C:\Users\O''Neil\a.png')"));
    expect(s, contains("Start-Process 'whatsapp://send?phone=963944000000'"));
    expect(s, contains(base64Encode(utf8.encode('مرحبا'))));
    for (final slot in [r"'$path'", r'phone=$phoneDigits', r"'$words'", '0x0D']) {
      expect(s, isNot(contains(slot)));
    }
  });
}
