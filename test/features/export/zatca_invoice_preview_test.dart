@Tags(['screenshots'])
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/export/invoice_image.dart';
import 'package:gold_shop_app/features/export/zatca_qr.dart';

import 'seed.dart';

class _DiskBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(File(key).readAsBytesSync());
}

Future<void> _loadFont(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(File(f).readAsBytesSync().buffer.asByteData()));
  }
  await l.load();
}

/// Preview: flutter test --run-skipped --tags screenshots test/features/export/zatca_invoice_preview_test.dart
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Saudi showcase invoice with the e-invoice QR', () async {
    await _loadFont('IBM Plex Sans Arabic', ['assets/fonts/IBMPlexSansArabic-Regular.ttf', 'assets/fonts/IBMPlexSansArabic-Medium.ttf', 'assets/fonts/IBMPlexSansArabic-Bold.ttf']);
    await _loadFont('Noto Naskh Arabic', ['assets/fonts/NotoNaskhArabic-Variable.ttf']);
    final f = FakeBackend(showcase: true, rate: 3.75);
    final sale = f.salesT['s3']!;
    final png = await renderInvoicePng(sale: sale, shop: testShop(), customerName: 'أبو خالد', options: testOptions, bundle: _DiskBundle(), zatca: ZatcaSeller.showcase);
    File(Platform.environment['OUT'] ?? '/tmp/zatca_invoice.png').writeAsBytesSync(png);
  }, skip: 'preview only');
}
