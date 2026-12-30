@Tags(['screenshots'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/export/export_assets.dart';
import 'package:gold_shop_app/features/export/doc_image.dart';
import 'package:gold_shop_app/features/export/export_models.dart';
import 'package:gold_shop_app/features/export/invoice_image.dart';
import 'package:gold_shop_app/features/export/pdf_report.dart';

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

ShopConfig _shop(String id) => ShopConfig.fromJson(id, (jsonDecode(File('shops/$id/shop.json').readAsStringSync()) as Map).cast<String, Object?>());

ExportAssets _assets(String id) {
  ByteData f(String p) => File(p).readAsBytesSync().buffer.asByteData();
  return ExportAssets(regular: f(FontAssets.regular), medium: f(FontAssets.medium), bold: f(FontAssets.bold), naskh: f(FontAssets.naskh), logo: File('shops/$id/logo.png').readAsBytesSync());
}

/// Preview: OUT=dir flutter test --run-skipped --tags screenshots test/features/export/aljoud_pdf_preview_test.dart
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final out = Platform.environment['OUT'] ?? '/tmp/pdfprev';
  Directory(out).createSync(recursive: true);

  for (final id in ['dar_dahab', 'al_joud']) {
    test('sales PDF + invoice · $id', () async {
      await _loadFont('IBM Plex Sans Arabic', ['assets/fonts/IBMPlexSansArabic-Regular.ttf', 'assets/fonts/IBMPlexSansArabic-Medium.ttf', 'assets/fonts/IBMPlexSansArabic-Bold.ttf']);
      await _loadFont('Noto Naskh Arabic', ['assets/fonts/NotoNaskhArabic-Variable.ttf']);
      HomeShop.saudi = id != 'dar_dahab';
      final seed = await seedData();
      final data = ExportData(sales: [...seed.sales, longNotesSale(), longNotesSale(extraLines: true)], purchases: seed.purchases, customerNames: seed.customerNames);
      final shop = _shop(id);
      final pdf = await buildSalesPdf(data: data, from: '2026-11-01', to: '2026-12-30', shop: shop, assets: _assets(id), options: testOptions);
      File('$out/${id}_sales.pdf').writeAsBytesSync(pdf.bytes);
      final inv = await renderInvoicePng(sale: longNotesSale(), shop: shop, customerName: 'أبو خالد', customerPhone: '0944 123 456', options: testOptions, bundle: _DiskBundle());
      File('$out/${id}_invoice.png').writeAsBytesSync(inv);
      if (id == 'al_joud') {
        for (final st in [DocStyle.classic, DocStyle.modern]) {
          final png = await renderInvoicePng(sale: longNotesSale(), shop: shop, customerName: 'أبو خالد', customerPhone: '0944 123 456', remainingUsd: 120, options: testOptions, bundle: _DiskBundle(), style: st);
          File('$out/${id}_invoice_${st.name}.png').writeAsBytesSync(png);
          final basket = await renderBasketInvoicePng(sales: [longNotesSale(), ...seed.sales.take(2)], shop: shop, customerName: 'أبو خالد', options: testOptions, bundle: _DiskBundle(), style: st);
          File('$out/${id}_basket_${st.name}.png').writeAsBytesSync(basket);
        }
      }
      HomeShop.saudi = false;
    }, skip: Platform.environment['OUT'] == null ? 'preview only' : null);
  }
}
