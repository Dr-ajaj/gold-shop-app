/// Invoice and customer-statement images (ivory 1080 px PNG) — shared with
/// WhatsApp & co. through the system share sheet.
///
/// Typical use from a screen:
/// ```dart
/// await shareSaleInvoice(ref, sale);            // sales / customers screens
/// await shareCustomerStatement(ref, customer);  // customer page
/// ```
/// The pure pieces ([buildInvoiceSpec], [buildStatementSpec],
/// [renderInvoicePng], [renderStatementPng]) take everything explicitly, so
/// they can be tested and reused.
library;

import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/shop_config.dart';
import '../../core/providers.dart';
import '../../data/data.dart';
import '../../data/showcase.dart';
import '../customers/customers_logic.dart';
import 'doc_image.dart';
import 'doc_image_styles.dart';
import 'export_models.dart';
import 'file_delivery.dart';
import 'zatca_qr.dart';

String _brandLine(ShopConfig shop) => '${shop.nameAr} · ${shop.nameEn.toUpperCase()}';

/// Invoice look of the Saudi base (مجوهرات الجود): the owner picked look A,
/// [DocStyle.classic] (2026-12-30), for the single invoice and the basket.
/// Dar Dahab always keeps [DocStyle.current].
const DocStyle saudiBaseInvoiceStyle = DocStyle.classic;

/// The invoice look of [shop].
DocStyle invoiceStyleOf(ShopConfig shop) => shop.saudiBase ? saudiBaseInvoiceStyle : DocStyle.current;

/// The golden thank-you under the invoice. The Saudi base says it in formal
/// Arabic and in English (two lines); Dar Dahab keeps its own words.
String invoiceThanks(ShopConfig shop) => shop.saudiBase
    ? 'نشكركم على ثقتكم الغالية، ويسعدنا خدمتكم دائماً\nThank you for your valued trust — always a pleasure to serve you'
    : 'شكراً لثقتكم بـ ${shop.nameAr}\nThanks For Your Trust In ${shop.nameEn}';

/// File-name stem of the shop: `dar_dahab` → `dardahab`.
String _stem(ShopConfig shop) => shop.shopId.replaceAll('_', '');

/// The invoice of one sale.
///
/// [remainingUsd] > 0 adds the «الباقي على الزبون» block. SYP lines are
/// converted at the rate stored on the sale (else [ExportOptions.defaultRate]).
DocImageSpec buildInvoiceSpec({
  required Sale sale,
  required ShopConfig shop,
  String? customerName,
  String? customerPhone,
  double remainingUsd = 0,
  ExportOptions options = const ExportOptions(),
  ZatcaSeller? zatca,
}) {
  final rate = options.rateOf(sale);
  final lines = sale.lines;
  // Saudi invoice (ZATCA): Arabic + English labels, VAT number and VAT line.
  final en = zatca != null;
  String l(String ar, String e) => en ? '$ar · $e' : ar;
  final rows = <(String, String)>[
    if (customerName != null && customerName.trim().isNotEmpty) (l('الاسم', 'Name'), customerName.trim()),
    if (customerPhone != null && customerPhone.trim().isNotEmpty) (l('رقم الهاتف', 'Phone'), customerPhone.trim()),
    (l('التاريخ', 'Date'), '${sale.date} · ${dayNameAr(sale.date)}'),
    (l('القطعة', 'Item'), sale.itemLabel),
    (l('العيار', 'Karat'), '${sale.karat}'),
    (l('الوزن', 'Weight'), tx('${fw(sale.weight)} غ', '${fw(sale.weight)} جم')),
    (l(tx('سعر الغرام', 'سعر الجرام'), 'Price/g'), LocalCur.money(sale.price)),
    if (zatca != null) ...[
      (l('الرقم الضريبي', 'VAT No'), zatca.vatNumber),
      (l('الضريبة 15٪', 'VAT 15%'), LocalCur.money(vatOf(sale.receivedUsd))),
    ],
  ];
  return DocImageSpec(
    title: zatca != null ? 'فاتورة ضريبية مبسطة · Simplified Tax Invoice' : tx('فاتورة مبيع', 'فاتورة بيع'),
    sub: _brandLine(shop),
    rows: rows,
    sections: [
      DocSection('القراءة', [weightWords(sale.weight)]),
      DocSection('الدفع', [
        for (var i = 0; i < lines.length; i++)
          '${lines[i].isChange ? '− ' : (i > 0 ? '+ ' : '')}${paymentLineText(lines[i], rate, options.liraMode, money: LocalCur.money)}',
        if (lines.any((l) => l.currency == Currency.syp)) 'سعر السوق: 1 \$ = ${liraText(rate, options.liraMode)}',
      ]),
      if (remainingUsd > 0.000001) DocSection(tx('الباقي على الزبون', 'المتبقي على العميل'), [LocalCur.money(remainingUsd)]),
    ],
    totalLabel: zatca != null ? 'المجموع شامل الضريبة · Total' : 'المجموع',
    totalValue: LocalCur.money(sale.receivedUsd),
    footer: invoiceThanks(shop),
    qrData: zatca != null ? zatcaQr(seller: zatca, at: sale.createdAt ?? DateTime.parse(sale.date), total: LocalCur.value(sale.receivedUsd)) : invoiceQrText(sale: sale, shop: shop, customerName: customerName),
  );
}

/// One invoice for several pieces bought together by one customer.
DocImageSpec buildBasketInvoiceSpec({
  required List<Sale> sales,
  required ShopConfig shop,
  String? customerName,
  String? customerPhone,
  double remainingUsd = 0,
  ExportOptions options = const ExportOptions(),
}) {
  final first = sales.first;
  final rate = options.rateOf(first);
  // Payment lines of the basket = the pieces' shares added back together.
  final merged = <String, PaymentLine>{};
  for (final s in sales) {
    for (final l in s.lines) {
      final k = '${l.method.key}|${l.currency.code}';
      final o = merged[k];
      merged[k] = l.withAmount((o?.amount ?? 0) + l.amount);
    }
  }
  final lines = merged.values.toList();
  final total = sales.fold<double>(0, (a, s) => a + s.receivedUsd);
  return DocImageSpec(
    title: tx('فاتورة مبيع', 'فاتورة بيع'),
    sub: _brandLine(shop),
    rows: [
      if (customerName != null && customerName.trim().isNotEmpty) ('الاسم', customerName.trim()),
      if (customerPhone != null && customerPhone.trim().isNotEmpty) ('رقم الهاتف', customerPhone.trim()),
      ('التاريخ', '${first.date} · ${dayNameAr(first.date)}'),
      ('عدد القطع', '${sales.length}'),
      (tx('الوزن الكلي', 'الوزن الإجمالي'), tx('${fw(sales.fold<double>(0, (a, s) => a + s.weight))} غ', '${fw(sales.fold<double>(0, (a, s) => a + s.weight))} جم')),
    ],
    sections: [
      DocSection('القطع', [
        for (var i = 0; i < sales.length; i++)
          tx('${i + 1}. ${sales[i].itemLabel} · عيار ${sales[i].karat} · ${fw(sales[i].weight)} غ · ${LocalCur.money(sales[i].price)}/غ', '${i + 1}. ${sales[i].itemLabel} · عيار ${sales[i].karat} · ${fw(sales[i].weight)} جم · ${LocalCur.money(sales[i].price)}/جم'),
      ]),
      DocSection('الدفع', [
        for (var i = 0; i < lines.length; i++)
          '${lines[i].isChange ? '− ' : (i > 0 ? '+ ' : '')}${paymentLineText(lines[i], rate, options.liraMode, money: LocalCur.money)}',
        if (lines.any((l) => l.currency == Currency.syp)) 'سعر السوق: 1 \$ = ${liraText(rate, options.liraMode)}',
      ]),
      if (remainingUsd > 0.000001) DocSection('المبلغ المتبقي على العميل', [LocalCur.money(remainingUsd)]),
    ],
    totalLabel: 'المجموع',
    totalValue: LocalCur.money(total),
    footer: invoiceThanks(shop),
      qrData: [
      tx('فاتورة مبيع · ${shop.nameAr}', 'فاتورة بيع · ${shop.nameAr}'),
      if ((customerName ?? '').trim().isNotEmpty) 'الاسم: ${customerName!.trim()}',
      'التاريخ: ${first.date}',
      for (var i = 0; i < sales.length; i++) tx('القطعة ${i + 1}: ${sales[i].itemLabel} · عيار ${sales[i].karat} · ${fw(sales[i].weight)} غ', 'القطعة ${i + 1}: ${sales[i].itemLabel} · عيار ${sales[i].karat} · ${fw(sales[i].weight)} جم'),
      'المجموع: ${LocalCur.money(total)}',
    ].join('\n'),
  );
}

/// The invoice summary encoded in the invoice's QR (plain text, readable
/// offline by any phone camera).
String invoiceQrText({required Sale sale, required ShopConfig shop, String? customerName}) {
  final name = customerName?.trim() ?? '';
  return [
    tx('فاتورة مبيع · ${shop.nameAr}', 'فاتورة بيع · ${shop.nameAr}'),
    if (name.isNotEmpty) 'الاسم: $name',
    'التاريخ: ${sale.date}',
    'القطعة: ${sale.itemLabel}',
    'العيار: ${sale.karat}',
    tx('الوزن: ${fw(sale.weight)} غ', 'الوزن: ${fw(sale.weight)} جم'),
    tx('سعر الغرام: ${LocalCur.money(sale.price)}', 'سعر الجرام: ${LocalCur.money(sale.price)}'),
    'المجموع: ${LocalCur.money(sale.receivedUsd)}',
  ].join('\n');
}

/// Account statement of one customer: his sales (newest first) and what he
/// still owes ([openDebts] = unpaid [Debt]s).
DocImageSpec buildStatementSpec({
  required ShopConfig shop,
  required String customerName,
  required String today,
  required List<Sale> sales,
  required List<Debt> openDebts,
}) {
  final owed = openDebts.fold(0.0, (a, d) => a + d.remainingUsd);
  return DocImageSpec(
    title: 'كشف حساب',
    sub: '$customerName · $today',
    rows: sales.isEmpty
        ? [('—', tx('لا توجد عمليات', 'لا توجد عمليات'))]
        : [
            for (final s in sales)
              (tx('${s.date} · ${s.itemLabel} · ${fw(s.weight)} غ', '${s.date} · ${s.itemLabel} · ${fw(s.weight)} جم'), LocalCur.money(s.receivedUsd)),
          ],
    sections: openDebts.isEmpty
        ? const []
        : [
            DocSection('مستحقات غير مسددة', [
              for (final d in openDebts)
                '${d.date} · ${d.note.trim().isEmpty ? 'دفعة مؤجلة' : d.note.trim()} · ${LocalCur.money(d.remainingUsd)}',
            ]),
          ],
    totalLabel: tx('الباقي عليك', 'المتبقي عليك'),
    totalValue: LocalCur.money(owed),
    footer: owed > 0 ? 'شكراً لتعاملكم معنا ✦' : tx('لا توجد عليك مستحقات، شكراً ✦', 'لا توجد عليك مستحقات، شكراً ✦'),
    minHeight: 0,
  );
}

Future<Uint8List> _render(DocImageSpec spec, ShopConfig shop, {AssetBundle? bundle, DocStyle style = DocStyle.current}) async {
  Uint8List? logoBytes;
  try {
    if (!shop.logoName) logoBytes = (await (bundle ?? rootBundle).load(shop.logoAsset)).buffer.asUint8List();
  } catch (_) {}
  final logo = await decodeLogo(logoBytes);
  try {
    return await renderDocPng(spec, shopName: shop.nameAr, footerBrand: _brandLine(shop), logo: logo, style: style, palette: DocPalette.of(shop.colors));
  } finally {
    logo?.dispose();
  }
}

/// PNG of the invoice (1080 × 1380, taller only when it needs to be).
Future<Uint8List> renderInvoicePng({
  required Sale sale,
  required ShopConfig shop,
  String? customerName,
  String? customerPhone,
  double remainingUsd = 0,
  ExportOptions options = const ExportOptions(),
  AssetBundle? bundle,
  ZatcaSeller? zatca,
  DocStyle? style,
}) => _render(
  buildInvoiceSpec(sale: sale, shop: shop, customerName: customerName, customerPhone: customerPhone, remainingUsd: remainingUsd, options: options, zatca: zatca),
  shop,
  bundle: bundle,
  style: style ?? invoiceStyleOf(shop),
);

/// PNG of one invoice for several pieces.
Future<Uint8List> renderBasketInvoicePng({
  required List<Sale> sales,
  required ShopConfig shop,
  String? customerName,
  String? customerPhone,
  double remainingUsd = 0,
  ExportOptions options = const ExportOptions(),
  AssetBundle? bundle,
  DocStyle? style,
}) => _render(
  buildBasketInvoiceSpec(sales: sales, shop: shop, customerName: customerName, customerPhone: customerPhone, remainingUsd: remainingUsd, options: options),
  shop,
  bundle: bundle,
  style: style ?? invoiceStyleOf(shop),
);

/// PNG of a customer's statement.
Future<Uint8List> renderStatementPng({
  required ShopConfig shop,
  required String customerName,
  required String today,
  required List<Sale> sales,
  required List<Debt> openDebts,
  AssetBundle? bundle,
}) => _render(
  buildStatementSpec(shop: shop, customerName: customerName, today: today, sales: sales, openDebts: openDebts),
  shop,
  bundle: bundle,
);

/// Renders the invoice and opens the share sheet (WhatsApp shows up there).
Future<DeliveryResult> shareInvoiceImage({
  required Sale sale,
  required ShopConfig shop,
  String? customerName,
  String? customerPhone,
  double remainingUsd = 0,
  ExportOptions options = const ExportOptions(),
  FileDelivery delivery = const PlatformFileDelivery(),
  AssetBundle? bundle,
  Rect? sharePositionOrigin,
  ZatcaSeller? zatca,
}) => Terms.inArabic(() async {
  final png = await renderInvoicePng(
    sale: sale,
    shop: shop,
    customerName: customerName,
    customerPhone: customerPhone,
    remainingUsd: remainingUsd,
    options: options,
    bundle: bundle,
    zatca: zatca,
  );
  return delivery.deliver(
    bytes: png,
    filename: '${_stem(shop)}_invoice_${sale.date}_${sale.id.substring(0, sale.id.length < 6 ? sale.id.length : 6)}.png',
    mime: 'image/png',
    text: customerName == null ? null : 'فاتورة: $customerName · ${sale.itemLabel}',
    sharePositionOrigin: sharePositionOrigin,
  );
});

Future<DeliveryResult> shareStatementImage({
  required ShopConfig shop,
  required String customerName,
  required String today,
  required List<Sale> sales,
  required List<Debt> openDebts,
  FileDelivery delivery = const PlatformFileDelivery(),
  AssetBundle? bundle,
  Rect? sharePositionOrigin,
}) => Terms.inArabic(() async {
  final png = await renderStatementPng(
    shop: shop,
    customerName: customerName,
    today: today,
    sales: sales,
    openDebts: openDebts,
    bundle: bundle,
  );
  return delivery.deliver(
    bytes: png,
    filename: '${_stem(shop)}_statement_$today.png',
    mime: 'image/png',
    text: 'كشف حساب: $customerName',
    sharePositionOrigin: sharePositionOrigin,
  );
});

/// Export options from the live app state: the lira mode setting and the
/// current dollar rate for sales that stored none.
ExportOptions exportOptionsOf(WidgetRef ref) {
  final fx = ref.read(pricesServiceProvider).current.fx;
  return ExportOptions(liraMode: ref.read(settingsRepoProvider).current.liraMode, defaultRate: fx?.sell ?? 0);
}

/// One-liner for screens: share the invoice image of [sale].
///
/// Looks up the customer's name and the part of the price still owed itself.
Future<DeliveryResult> shareSaleInvoice(WidgetRef ref, Sale sale, {Rect? sharePositionOrigin}) => Terms.inArabic(() async {
  if (NumMask.on) throw DataException.permission; // «وضع الخصوصية»
  ensureCanSend(ref);
  String? name, phone;
  var remaining = 0.0;
  final cid = sale.customerId;
  if (cid != null) {
    final repo = ref.read(customersRepoProvider);
    final cu = await repo.watchCustomer(cid).first;
    name = cu?.name;
    phone = cu?.phone;
    for (final d in await repo.watchDebts(cid).first) {
      if (d.saleId == sale.id) remaining = d.remainingUsd;
    }
  }
  return shareInvoiceImage(
    sale: sale,
    shop: ref.read(shopConfigProvider),
    customerName: name,
    customerPhone: phone,
    remainingUsd: remaining,
    options: exportOptionsOf(ref),
    delivery: WhatsAppDirectDelivery(base: ref.read(fileDeliveryProvider), phoneDigits: phone == null ? '' : waPhone(phone)),
    sharePositionOrigin: sharePositionOrigin,
    // «حساب العرض» is the Saudi sample: its invoice carries the e-invoice QR.
    zatca: ref.read(featureOpenProvider(Features.zatca)) && ref.read(authServiceProvider).current.user?.email == Showcase.email ? ZatcaSeller.showcase : null,
  );
});

/// What to say when sending failed.
/// The reason goes to the debug log (the toast stays short).
String sendErrorText(Object e) {
  debugPrint('send failed: ${e.runtimeType}: $e');
  return e is DataException && e.code == 'tool_locked' ? e.messageAr : tr('تعذّر التصدير');
}

/// Sending is part of the shop's package (v172).
void ensureCanSend(WidgetRef ref) {
  if (!ref.read(featureOpenProvider(Features.whatsapp))) throw const DataException('tool_locked', 'إرسال الفواتير غير مفعّل لهذا المحل');
}

/// Shares one invoice for all [sales] (a basket of one customer).
Future<DeliveryResult> shareBasketInvoice(WidgetRef ref, List<Sale> sales, {Rect? sharePositionOrigin}) => Terms.inArabic(() async {
  if (NumMask.on) throw DataException.permission;
  ensureCanSend(ref);
  if (sales.length == 1) return shareSaleInvoice(ref, sales.first, sharePositionOrigin: sharePositionOrigin);
  String? name, phone;
  var remaining = 0.0;
  final cid = sales.first.customerId;
  final ids = {for (final s in sales) s.id};
  if (cid != null) {
    final repo = ref.read(customersRepoProvider);
    final cu = await repo.watchCustomer(cid).first;
    name = cu?.name;
    phone = cu?.phone;
    for (final d in await repo.watchDebts(cid).first) {
      if (ids.contains(d.saleId)) remaining += d.remainingUsd;
    }
  }
  final shop = ref.read(shopConfigProvider);
  final png = await renderBasketInvoicePng(
    sales: sales, shop: shop, customerName: name, customerPhone: phone, remainingUsd: remaining, options: exportOptionsOf(ref),
  );
  final delivery = WhatsAppDirectDelivery(base: ref.read(fileDeliveryProvider), phoneDigits: phone == null ? '' : waPhone(phone));
  return delivery.deliver(
    bytes: png,
    filename: '${_stem(shop)}_invoice_${sales.first.date}_${sales.length}pcs.png',
    mime: 'image/png',
    text: name == null ? null : 'فاتورة: $name · ${sales.length} قطع',
    sharePositionOrigin: sharePositionOrigin,
  );
});

/// One-liner for the customer page: share the account statement image.
Future<DeliveryResult> shareCustomerStatement(WidgetRef ref, Customer customer, {Rect? sharePositionOrigin}) => Terms.inArabic(() async {
  if (NumMask.on) throw DataException.permission; // «وضع الخصوصية»
  ensureCanSend(ref);
  final sales = await ref.read(salesRepoProvider).watchSales(customerId: customer.id).first;
  final debts = await ref.read(customersRepoProvider).watchDebts(customer.id).first;
  return shareStatementImage(
    shop: ref.read(shopConfigProvider),
    customerName: customer.name,
    today: ref.read(todayProvider),
    sales: sales,
    openDebts: [for (final d in debts) if (!d.isPaid) d],
    delivery: WhatsAppDirectDelivery(base: ref.read(fileDeliveryProvider), phoneDigits: waPhone(customer.phone)),
    sharePositionOrigin: sharePositionOrigin,
  );
});
