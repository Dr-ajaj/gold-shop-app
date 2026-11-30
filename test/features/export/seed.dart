import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/export/export_assets.dart';
import 'package:gold_shop_app/features/export/export_models.dart';

/// The seeded demo data of the data layer (= the 4 sales of the reference PDF).
Future<ExportData> seedData() async {
  final f = FakeBackend(signedInAs: Role.owner);
  final customers = await f.customers.watchCustomers().first;
  return ExportData(
    sales: await f.sales.watchSales().first,
    purchases: await f.purchases.watchPurchases().first,
    expenses: await f.expenses.watchExpenses().first,
    customerNames: {for (final c in customers) c.id: c.name},
  );
}

ShopConfig testShop() => ShopConfig.fromJson(
  'dar_dahab',
  (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>(),
);

/// Fonts + logo straight from disk (no asset bundle in plain tests).
ExportAssets testAssets() {
  ByteData f(String p) => File(p).readAsBytesSync().buffer.asByteData();
  return ExportAssets(
    regular: f(FontAssets.regular),
    medium: f(FontAssets.medium),
    bold: f(FontAssets.bold),
    naskh: f(FontAssets.naskh),
    logo: File('shops/dar_dahab/logo.png').readAsBytesSync(),
  );
}

const testOptions = ExportOptions(liraMode: LiraMode.both, defaultRate: 154.75);
