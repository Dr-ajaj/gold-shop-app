/// The Saudi sample shop end to end: PDF, Excel and the invoice image reach
/// the delivery (the step that failed on the web).
library;

import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/app/app.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/export/export_service.dart';
import 'package:gold_shop_app/features/export/file_delivery.dart';
import 'package:gold_shop_app/features/export/invoice_image.dart';

import 'app_harness.dart';

class _Files implements FileDelivery {
  final made = <(String, Uint8List)>[];
  @override
  Future<DeliveryResult> deliver({required Uint8List bytes, required String filename, required String mime, String? text, Rect? sharePositionOrigin}) async {
    made.add((filename, bytes));
    return const DeliveryResult(message: 'الملف جاهز ✓');
  }
}

void main() {
  for (final branches in [false, true]) {
    testWidgets('Saudi sample${branches ? ' (branches)' : ''}: PDF, Excel and invoice are made', (t) async {
      final files = _Files();
      final c = await pumpApp(t, port, branches: branches, more: [fileDeliveryProvider.overrideWithValue(files)]);
      final ref = t.element(find.byType(GoldShopApp)) as WidgetRef;
      final pdf = (await t.runAsync(() => runExport(ref, ExportKind.pdf, '2020-01-01', '2030-12-31')))!;
      expect(pdf.message, 'الملف جاهز ✓');
      final xlsx = (await t.runAsync(() => runExport(ref, ExportKind.xlsx, '2020-01-01', '2030-12-31')))!;
      expect(xlsx.message, 'الملف جاهز ✓');
      final sale = (await t.runAsync(() => c.read(salesRepoProvider).watchSales().first))!.first;
      final inv = await t.runAsync(() => shareSaleInvoice(ref, sale));
      expect(inv!.message, 'الملف جاهز ✓');
      expect([for (final f in files.made) f.$1.split('.').last], ['pdf', 'xlsx', 'png']);
      expect(files.made.every((f) => f.$2.length > 1000), isTrue);
    });
  }
}
