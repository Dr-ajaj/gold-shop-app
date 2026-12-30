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

/// مجوهرات الجود: a Syrian shop on the Saudi base.
ShopConfig aljoudShop() => ShopConfig.fromJson(
  'al_joud',
  (jsonDecode(File('shops/al_joud/shop.json').readAsStringSync()) as Map).cast<String, Object?>(),
);

/// A sale with long notes: 15.29 g (long reading), fee 0.085 g/g and a lira
/// cash payment plus more lines ([extraLines]) for a payment text that wraps.
Sale longNotesSale({bool extraLines = false}) {
  final pays = [
    const PaymentLine(method: PayMethod.cash, currency: Currency.syp, amount: 255827),
    if (extraLines) ...const [
      PaymentLine(method: PayMethod.shamcash, currency: Currency.syp, amount: 143000),
      PaymentLine(method: PayMethod.card, currency: Currency.usd, amount: 300),
      PaymentLine(method: PayMethod.cash, currency: Currency.usd, amount: 250),
      PaymentLine(method: PayMethod.change, currency: Currency.usd, amount: 20),
    ],
  ];
  return Sale(
    id: extraLines ? 'long02' : 'long01', date: '2026-12-21', karat: 21, price: 103.5, weight: 15.29, fee: 0.085,
    note: 'خاتم ألماس محيّر', receivedUsd: receivedUSD(pays, 143), payments: pays, rate: 143,
  );
}
