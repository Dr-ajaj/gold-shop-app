/// مجوهرات الجود (shops/al_joud: a Syrian shop on the Saudi base) before its
/// trial: every tool in «أدوات المحل» and «أدوات إضافية» opens, takes typical
/// values and saves without an error or an overflow, in the lira (the Syrian
/// market) and in the riyal (the Saudi one), as the owner and as staff, on a
/// phone upright, sideways and on a desktop. In the Syrian market no Saudi
/// word is left (ر.س, ريال, مدى, ZATCA, هيئة الزكاة, جرام), and nothing of Dar
/// Dahab's shows anywhere on the Saudi base.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/app/app.dart';
import 'package:gold_shop_app/app/router.dart';
import 'package:gold_shop_app/core/widgets/header_chips.dart';
import 'package:gold_shop_app/features/diamond/show_app.dart';
import 'package:gold_shop_app/features/diamond/show_view.dart';
import 'package:gold_shop_app/features/export/export_service.dart';
import 'package:gold_shop_app/features/export/file_delivery.dart';
import 'package:gold_shop_app/features/export/invoice_image.dart';
import 'package:gold_shop_app/features/purchases/purchases_providers.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';
import 'package:gold_shop_app/features/sales/widgets/sale_form.dart';
import 'package:gold_shop_app/features/sales/widgets/ui.dart' show SegControl;
import 'package:gold_shop_app/features/settings/widgets/theme_switch.dart';
import 'package:gold_shop_app/features/workshop/order_delivery_sheet.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/prices/live_prices_service.dart';
import 'package:gold_shop_app/features/settings/data/app_lock.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/data/update_service.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:gold_shop_app/features/tools/price_alert_strip.dart';
import 'package:material_ui/material_ui.dart';

class _NoBio implements BiometricAuth {
  @override
  Future<Set<BiometricKind>> available() async => {};
  @override
  Future<bool> authenticate(String reasonAr) async => false;
}

const _port = Size(412, 915), _land = Size(915, 412), _desk = Size(1366, 820);
const _sizes = {'portrait': _port, 'landscape': _land, 'desktop': _desk};

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await t.pump(const Duration(milliseconds: 400));
  }
}

final _json = (jsonDecode(File('shops/al_joud/shop.json').readAsStringSync()) as Map).cast<String, Object?>();

/// The Al-Joud app as `main()` sets it, on sample data.
Future<FakeBackend> _pump(WidgetTester t, Size size, {Role role = Role.owner, bool riyal = false, FileDelivery? files}) async {
  final shop = ShopConfig.fromJson('al_joud', _json, dir: 'shops/dar_dahab'); // bundled pictures (Al-Joud's are copied in at build time);
  HomeShop.saudi = shop.saudiBase;
  HomeShop.country = shop.country;
  Terms.saudi = HomeShop.saudiByDefault;
  AppMarket.current = Market.syria;
  addTearDown(() {
    HomeShop.saudi = Terms.saudi = false;
    HomeShop.country = '';
    AppMarket.current = Market.syria;
  });
  t.view.physicalSize = size * 2;
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  final f = FakeBackend(signedInAs: role, openTools: true);
  final now = f.clock.now();
  f.snapshotsT
    ..clear()
    ..addAll([
      PriceSnapshot(id: 's', takenAt: now, source: PriceSourceKind.spToday, gold: const {
        24: KaratPrice(usdBuy: 104, usdSell: 108, sypBuy: 18700, sypSell: 19000),
        21: KaratPrice(usdBuy: 90, usdSell: 95, sypBuy: 16350, sypSell: 16650),
        18: KaratPrice(usdBuy: 77, usdSell: 81, sypBuy: 14000, sypSell: 14270),
      }),
      PriceSnapshot(id: 'f', takenAt: now, source: PriceSourceKind.telegram, fx: const FxRate(buy: 110, sell: 112)),
      PriceSnapshot(id: 'w', takenAt: now, source: PriceSourceKind.world, gold: const {
        24: KaratPrice(usdBuy: 140, usdSell: 140),
        21: KaratPrice(usdBuy: 122.5, usdSell: 122.5),
        18: KaratPrice(usdBuy: 105, usdSell: 105),
      }),
    ]);
  if (riyal) f.settingsV = f.settingsV.withDisplayCurrency(DisplayCurrency.sar); // chosen by the owner
  final prices = LivePricesService(settings: f.settings, snapshots: f.priceSnapshots, clock: f.clock, saudiNow: () => AppMarket.saudi, fetch: (_) async => throw const SocketException('offline'));
  addTearDown(prices.dispose);
  await t.pumpWidget(ProviderScope(
    overrides: [
      shopConfigProvider.overrideWithValue(shop),
      priceAlertHitsProvider.overrideWithValue(const []),
      lockStoreProvider.overrideWithValue(InMemoryLockStore()),
      biometricProvider.overrideWithValue(_NoBio()),
      appVersionProvider.overrideWithValue('1.3.40'),
      updateCheckerProvider.overrideWithValue(UpdateChecker(fetch: (_) async => throw const SocketException('offline'))),
      dataBackendProvider.overrideWithValue(DataBackend.fake(f, prices: prices)),
      if (files != null) fileDeliveryProvider.overrideWithValue(files),
    ],
    child: MediaQuery.fromView(
      view: t.view,
      child: Builder(builder: (c) => MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: true), child: GoldShopApp(router: buildRouter(auth: f.auth)))),
    ),
  ));
  await _settle(t);
  expect(AppMarket.current, riyal ? Market.saudi : Market.syria);
  return f;
}

class _Files implements FileDelivery {
  final made = <(String, Uint8List)>[];
  @override
  Future<DeliveryResult> deliver({required Uint8List bytes, required String filename, required String mime, String? text, Rect? sharePositionOrigin}) async {
    made.add((filename, bytes));
    return const DeliveryResult(message: 'الملف جاهز ✓');
  }
}

const _tabs = [Icons.home_outlined, Icons.bar_chart_outlined, Icons.people_outline, Icons.handyman_outlined, Icons.settings_outlined];

/// Every section of the app, and the workshop's own ones.
Future<void> _walkTabs(WidgetTester t, {required bool syria, bool all = true}) async {
  for (final icon in [..._tabs.skip(1), _tabs.first]) {
    final f = find.byIcon(icon).hitTestable();
    if (f.evaluate().isEmpty) {
      if (all) _issues.add('no section $icon'); // staff: the sections their role has
      continue;
    }
    await t.tap(f.first);
    await _settle(t);
    _noError(t, 'section $icon');
    _checkWords('section $icon', syria: syria);
    _checkNumbers('section $icon');
    if (icon == Icons.handyman_outlined) {
      for (final s in [tr('التفصيل'), tr('الإصلاح'), tr('الورش')]) {
        final x = find.text(s).hitTestable();
        if (x.evaluate().isEmpty) continue;
        await t.tap(x.first);
        await _settle(t);
        _noError(t, 'workshop «$s»');
        _checkWords('workshop «$s»', syria: syria);
      }
    }
  }
}

/// Every text on screen, for the wording checks.
String _texts() => [
      for (final e in find.byType(Text).evaluate()) (e.widget as Text).data ?? (e.widget as Text).textSpan?.toPlainText() ?? '',
      for (final e in find.byType(RichText).evaluate()) (e.widget as RichText).text.toPlainText(),
      for (final e in find.byType(EditableText).evaluate()) (e.widget as EditableText).controller.text,
    ].join('\n');

const _saudiWords = ['ر.س', 'ريال', 'مدى', 'ZATCA', 'هيئة الزكاة', 'جرام', 'جم '];
const _syrianWords = ['ل.س', 'ليرة', 'شام كاش', 'غرام', 'سانتي', 'المصاريف'];
const _darDahab = ['دار دهب', 'دار ذهب', 'عبد الرحمن', 'عبدالرحمن', 'dardahab', 'سامر', 'layla'];

void _checkWords(String where, {required bool syria}) {
  final s = _texts();
  String around(int i) => s.substring((i - 40).clamp(0, s.length), (i + 40).clamp(0, s.length)).replaceAll('\n', ' / ');
  for (final w in [..._darDahab, ...syria ? _saudiWords : _syrianWords]) {
    // «مليغرام» is the Saudi word for a thousandth of a gram.
    final i = w == 'غرام' ? s.indexOf(RegExp(r'(?<!مل[يى])غرام')) : s.indexOf(w);
    if (i >= 0) _issues.add('$where shows «$w»: …${around(i)}…');
  }
}

Future<void> _openSettings(WidgetTester t) async {
  final icon = find.byIcon(Icons.settings_outlined).hitTestable();
  await t.tap(icon.first);
  await _settle(t);
}

Future<void> _openGroup(WidgetTester t, String id) async {
  final pick = find.byKey(ValueKey('groupPick_$id'));
  final tile = find.byKey(ValueKey('group_$id'));
  final target = pick.evaluate().isNotEmpty ? pick : tile;
  await t.ensureVisible(target);
  await _settle(t);
  if (pick.evaluate().isNotEmpty) {
    await t.tap(pick);
  } else {
    // The header of the group (its first text).
    await t.tap(find.descendant(of: tile, matching: find.byType(Text)).first);
  }
  await _settle(t);
}

/// What went wrong, all of it, so one run shows every problem.
final _issues = <String>[];

void _noError(WidgetTester t, String where) {
  final e = t.takeException();
  if (e == null) return;
  final deep = e is FlutterError ? e.toStringDeep() : '$e';
  final lib = RegExp(r'package:gold_shop_app/[^ )]+|lib/[a-z_/]+\.dart:\d+').allMatches(deep).map((m) => m[0]).toSet().take(4).join(', ');
  _issues.add('$where: ${deep.split('\n').first} [$lib]');
}

/// The widget a layout error names, where the error message itself does not.
void _watchErrors() {
  final orig = FlutterError.onError;
  FlutterError.onError = (d) {
    final m = RegExp(r'The relevant error-causing widget was:\s*\n\s*(.+)\n\s*(\S+)').firstMatch(d.toString());
    if (m != null) _issues.add('  ↳ ${m[1]!.trim()} ${m[2]!.replaceAll('file:///home/claude/wt-j/', '')} · ${d.exceptionAsString().split('\n').first}');
    orig?.call(d);
  };
  addTearDown(() => FlutterError.onError = orig);
}

/// Opens a row by its title, checks it, and goes back.
Future<void> _visit(WidgetTester t, String group, String title, {required bool syria, Future<void> Function(WidgetTester t)? use}) async {
  _shown = title;
  final row = find.byKey(ValueKey('row_$title'));
  expect(row, findsOneWidget, reason: 'row «$title» missing');
  await t.ensureVisible(row);
  await _settle(t);
  await t.tap(row);
  await _settle(t);
  _noError(t, '«$title» open');
  _checkWords('«$title»', syria: syria);
  if (use != null) {
    await use(t);
    await _settle(t);
    _noError(t, '«$title» use');
    _checkWords('«$title» after use', syria: syria);
  }
  // Back to «الإعدادات» (a tool may have opened a page of its own).
  for (var i = 0; i < 3 && find.byKey(ValueKey('row_$title')).hitTestable().evaluate().isEmpty; i++) {
    final nav = t.state<NavigatorState>(find.byType(Navigator).last);
    if (!nav.canPop()) break;
    nav.pop();
    await _settle(t);
  }
  _noError(t, '«$title» back');
}

String _shown = '';

/// Odd numbers a broken sum would leave on screen.
void _checkNumbers(String where) {
  final s = _texts();
  for (final w in ['NaN', 'Infinity', 'null', '-0.00']) {
    if (s.contains(w)) _issues.add('$where shows «$w»');
  }
}

Future<void> _type(WidgetTester t, String key, String v) async {
  final f = find.byKey(ValueKey(key));
  if (f.evaluate().isEmpty) return _issues.add('«$_shown»: no field $key');
  await t.ensureVisible(f.first);
  await t.enterText(find.descendant(of: f.first, matching: find.byType(EditableText)).evaluate().isEmpty ? f.first : find.descendant(of: f.first, matching: find.byType(EditableText)).first, v);
  await _settle(t);
}

Future<void> _press(WidgetTester t, Finder f, String what) async {
  if (f.evaluate().isEmpty) return _issues.add('«$_shown»: no $what');
  await t.ensureVisible(f.last);
  await _settle(t);
  await t.tap(f.last, warnIfMissed: false);
  await _settle(t);
}

/// Typical values for each tool, then what they must show.
Map<String, Future<void> Function(WidgetTester t)> _uses(FakeBackend f) => {
  'دراسة الجدوى': (t) async {
    await _type(t, 'studyRent', '500');
    await _type(t, 'studyPay', '300');
    await _type(t, 'studyOther', '200');
    await _type(t, 'studySetup', '5000');
    await _type(t, 'studyGrams', '100');
    _checkNumbers('«دراسة الجدوى»');
  },
  'قيمة ذهبك الآن': (t) async {
    final total = find.byKey(const ValueKey('wealthTotal'));
    if (total.evaluate().isEmpty || RegExp(r'^0 ').hasMatch(t.widget<Text>(total).data ?? '')) _issues.add('«قيمة ذهبك الآن»: no total');
    await _press(t, find.text(tr('على سعر البيع')), 'sell side');
    _checkNumbers('«قيمة ذهبك الآن»');
  },
  'تنبيه السعر': (t) async {
    final before = f.diamond.targetsT.length;
    await _press(t, find.text(tr('سعر جديد أنتظره')), 'new target button');
    await _type(t, 'targetPrice', '50');
    await _press(t, find.text(tr('حفظ')), 'save');
    if (f.diamond.targetsT.length != before + 1) _issues.add('«تنبيه السعر»: target not saved');
    _checkNumbers('«تنبيه السعر»');
  },
  'مناسباتك': (t) async {
    await _press(t, find.byKey(const ValueKey('occasionAdd')), 'add');
    await _press(t, find.text(tr('مناسبة أخرى')), 'own occasion');
    await _type(t, 'occasionName', 'ذكرى الافتتاح');
    await _press(t, find.byKey(const ValueKey('occasionSave')), 'save');
    if (!f.diamond.occasionsT.values.any((o) => o.name == 'ذكرى الافتتاح')) _issues.add('«مناسباتك»: occasion not saved');
  },
  'مبيعات المواسم': (t) async {
    await _press(t, find.byKey(const ValueKey('seasonAdd')), 'add');
    await _type(t, 'seasonName', 'موسم الأعراس');
    await _press(t, find.byKey(const ValueKey('seasonSave')), 'save');
    if (find.textContaining('موسم الأعراس').evaluate().isEmpty) _issues.add('«مبيعات المواسم»: season not shown');
    _checkNumbers('«مبيعات المواسم»');
  },
  'الألبوم الخاص': (t) async {
    await _press(t, find.byKey(const ValueKey('albumNew')), 'new album');
    await _press(t, find.text(tr('حفظ')), 'save'); // nothing chosen: it only says so
  },
  'ملخص اليوم': (t) async {
    final sw = find.byType(Switch);
    if (sw.evaluate().isNotEmpty) await _press(t, sw, 'switch');
  },
  'المصاريف': (t) async => _expense(t, f),
  'المصروفات': (t) async => _expense(t, f),
  'إغلاق الصندوق اليومي': (t) async {
    await _press(t, find.text(tr('إغلاق الصندوق')), 'close button');
    final ok = find.text(tr('تأكيد'));
    if (ok.evaluate().isNotEmpty) await _press(t, ok, 'confirm');
    _checkNumbers('«إغلاق الصندوق اليومي»');
  },
  'حاسبة زكاة الذهب': (t) async {
    await _type(t, 'zakat_21', '120');
    await _type(t, 'zakat_24', '15');
    _checkNumbers('«حاسبة زكاة الذهب»');
  },
  for (final n in ['ذهب التعويض', 'القطع الراكدة', 'المعرض الحي', 'المخزون', 'المعروضات', 'لوحة المالك', 'الأفرع']) n: (t) async => _checkNumbers('«$n»'),
};

Future<void> _expense(WidgetTester t, FakeBackend f) async {
  final before = f.expensesT.length;
  await _type(t, 'xAmt', '150');
  await _press(t, find.text(tr('إضافة')), 'add');
  if (f.expensesT.length != before + 1) _issues.add('«$_shown»: expense not saved');
}

final _anyRow = find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('row_'));

/// The rows of a group: under its tile upright, beside it sideways.
List<String> _rowTitles(String group) {
  final tile = find.byKey(ValueKey('group_$group'));
  final rows = tile.evaluate().isEmpty ? _anyRow : find.descendant(of: tile, matching: _anyRow);
  return [for (final e in rows.evaluate()) (e.widget.key! as ValueKey<String>).value.substring(4)];
}

void main() {
  for (final MapEntry(key: name, value: size) in _sizes.entries) {
    for (final riyal in [false, true]) {
      final cur = riyal ? 'riyal' : 'lira';
      testWidgets('owner · $cur · $name: every tool opens, takes values and saves clean', (t) async {
        _issues.clear();
        _watchErrors();
        final f = await _pump(t, size, riyal: riyal);
        final uses = _uses(f);
        _noError(t, 'home');
        _checkWords('home', syria: !riyal);
        await _openSettings(t);
        _checkWords('settings', syria: !riyal);
        for (final g in ['tools', 'extra']) {
          await _openGroup(t, g);
          final titles = _rowTitles(g);
          // ignore: avoid_print
          print('$cur $name $g: $titles');
          for (final title in titles) {
            await _visit(t, g, title, syria: !riyal, use: uses[title]);
            if (!uses.containsKey(title)) _issues.add('no typical values for «$title»');
          }
        }
        expect(_issues, isEmpty, reason: _issues.join('\n'));
      });
    }
  }
  for (final riyal in [false, true]) {
    final cur = riyal ? 'riyal' : 'lira';
    for (final MapEntry(key: name, value: size) in _sizes.entries) {
      testWidgets('owner · $cur · $name: every section, a sale, a purchase form, theme', (t) async {
        _issues.clear();
        _watchErrors();
        final f = await _pump(t, size, riyal: riyal);
        final c = ProviderScope.containerOf(t.element(find.byType(GoldShopApp)));
        await _walkTabs(t, syria: !riyal);

        // A sale typed as a shop does: the weight, the money, «حفظ».
        final sales = f.salesT.length;
        c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
        await _settle(t);
        _checkWords('sale form', syria: !riyal);
        final weight = find.descendant(of: find.byWidgetPredicate((w) => w is Semantics && w.properties.label == tx('وزن القطعة بالغرام', 'وزن القطعة بالجرام')), matching: find.byType(TextField));
        await t.enterText(weight.first, '5');
        await _settle(t);
        final pay = find.descendant(of: find.byType(PayLineRow).first, matching: find.byType(TextField));
        await t.enterText(pay.first, riyal ? '2300' : '480');
        await _settle(t);
        await _press(t, find.descendant(of: find.byType(SaleFormCard), matching: find.text(tr('حفظ'))), 'sale save');
        await t.pump(const Duration(seconds: 5));
        await _settle(t);
        _noError(t, 'sale');
        if (f.salesT.length != sales + 1) _issues.add('sale not saved');
        _checkWords('after a sale', syria: !riyal);
        _checkNumbers('after a sale');

        // The home's own sections: buying and exchanging.
        for (final seg in [tr('شراء'), tx('تبديل', 'استبدال'), tr('بيع')]) {
          final x = find.descendant(of: find.byWidgetPredicate((w) => w is SegControl), matching: find.text(seg));
          if (x.evaluate().isEmpty) {
            _issues.add('no home section «$seg»');
            continue;
          }
          await t.ensureVisible(x.first);
          await _settle(t);
          await t.tap(x.first);
          await _settle(t);
          _noError(t, 'home «$seg»');
          _checkWords('home «$seg»', syria: !riyal);
          _checkNumbers('home «$seg»');
        }

        // A customer, the debt payment form.
        await t.tap(find.byIcon(Icons.people_outline).hitTestable().first);
        await _settle(t);
        final someone = f.customersT.values.firstWhere((x) => find.text(x.name).hitTestable().evaluate().isNotEmpty, orElse: () => f.customersT.values.first);
        final row = find.text(someone.name).hitTestable();
        if (row.evaluate().isEmpty) {
          _issues.add('no customer on screen');
        } else {
          await t.tap(row.first);
          await _settle(t);
          _noError(t, 'customer');
          _checkWords('customer', syria: !riyal);
          _checkNumbers('customer');
          await _press(t, find.text(tr('+ تسجيل دفعة')), 'debt payment button');
          _noError(t, 'debt payment form');
          _checkWords('debt payment form', syria: !riyal);
          // Back out of the sheet and the customer, whichever navigator holds them.
          for (var i = 0; i < 4 && find.byIcon(Icons.home_outlined).hitTestable().evaluate().isEmpty; i++) {
            final navs = [for (final e in find.byType(Navigator).evaluate().toList().reversed) (e as StatefulElement).state as NavigatorState];
            final nav = navs.where((n) => n.canPop()).firstOrNull;
            if (nav == null) break;
            nav.pop();
            await _settle(t);
          }
          // On a wide screen the customer stays beside the list: that is fine.
        }
        await t.tap(find.byIcon(Icons.home_outlined).hitTestable().first);
        await _settle(t);

        // A custom order and a repair handed over to the customer.
        for (final kind in [OrderKind.custom, OrderKind.repair]) {
          final o = f.ordersT.values.where((o) => o.kind == kind && o.status != OrderStatus.delivered).firstOrNull;
          if (o == null) {
            _issues.add('no open ${kind.name} in the sample');
            continue;
          }
          final ctx = t.element(find.byType(Scaffold).hitTestable().first);
          final done = showDeliverySheet(ctx, o);
          await _settle(t);
          _noError(t, 'deliver ${kind.name}');
          _checkWords('deliver ${kind.name}', syria: !riyal);
          final w = find.descendant(of: find.byKey(const ValueKey('deliverWeight')), matching: find.byType(EditableText));
          if (w.evaluate().isNotEmpty) await t.enterText(w.first, '6');
          final pr = find.descendant(of: find.byKey(const ValueKey('deliverPrice')), matching: find.byType(EditableText));
          if (pr.evaluate().isNotEmpty) await t.enterText(pr.first, riyal ? '2500' : '600');
          await _settle(t);
          _checkNumbers('deliver ${kind.name}');
          await _press(t, find.byKey(const ValueKey('deliverConfirm')), 'deliver button');
          await t.pump(const Duration(seconds: 5));
          await _settle(t);
          _noError(t, 'delivered ${kind.name}');
          if (f.ordersT[o.id]?.status != OrderStatus.delivered) {
            _issues.add('${kind.name} not delivered');
            final nav = t.state<NavigatorState>(find.byType(Navigator).last);
            if (nav.canPop()) nav.pop();
            await _settle(t);
          }
          await t.runAsync(() => done.timeout(const Duration(seconds: 1), onTimeout: () => false));
        }

        c.read(purchaseFormProvider.notifier).open(const PurchaseFormRequest());
        await _settle(t);
        _noError(t, 'purchase form');
        _checkWords('purchase form', syria: !riyal);
        c.read(purchaseFormProvider.notifier).close();
        await _settle(t);

        // The theme spreads from its switch and back.
        await _openSettings(t);
        await _openGroup(t, 'app');
        final sw = find.byType(ThemeSwitch);
        await _press(t, sw, 'theme switch');
        await t.pump(const Duration(seconds: 1));
        await _settle(t);
        await _press(t, sw, 'theme switch');
        await t.pump(const Duration(seconds: 1));
        await _settle(t);
        _noError(t, 'theme');
        expect(_issues, isEmpty, reason: _issues.join('\n'));
      });
    }

    testWidgets('$cur: PDF, Excel and the invoice; no Saudi word in the Syrian Excel', (t) async {
      _issues.clear();
      final files = _Files();
      final f = await _pump(t, _port, riyal: riyal, files: files);
      final ref = t.element(find.byType(GoldShopApp)) as WidgetRef;
      expect((await t.runAsync(() => runExport(ref, ExportKind.pdf, '2020-01-01', '2030-12-31')))!.message, 'الملف جاهز ✓');
      expect((await t.runAsync(() => runExport(ref, ExportKind.xlsx, '2020-01-01', '2030-12-31')))!.message, 'الملف جاهز ✓');
      expect((await t.runAsync(() => shareSaleInvoice(ref, f.salesT.values.first)))!.message, 'الملف جاهز ✓');
      expect([for (final x in files.made) x.$1.split('.').last], ['pdf', 'xlsx', 'png']);
      final xml = [for (final e in ZipDecoder().decodeBytes(files.made[1].$2)) if (e.isFile && e.name.endsWith('.xml')) utf8.decode(e.content as List<int>)].join();
      for (final w in [..._darDahab, if (!riyal) ..._saudiWords.where((w) => w != 'جم ')]) {
        final i = xml.indexOf(w);
        expect(i, -1, reason: 'Excel shows «$w»: ${i < 0 ? '' : xml.substring((i - 60).clamp(0, xml.length), (i + 30).clamp(0, xml.length))}');
      }
    });

    testWidgets('$cur: the language row only in the riyal (Saudi) market', (t) async {
      await _pump(t, _port, riyal: riyal);
      await t.tap(find.byType(AccountChip).first);
      await _settle(t);
      expect(find.byKey(const ValueKey('languageRow')), riyal ? findsOneWidget : findsNothing);
    });

    for (final role in [Role.sales, Role.manager, Role.viewer]) {
      testWidgets('${role.key} · $cur: every section opens clean; settings as the role allows', (t) async {
        _issues.clear();
        _watchErrors();
        await _pump(t, _port, role: role, riyal: riyal);
        await _walkTabs(t, syria: !riyal, all: false);
        await _openSettings(t);
        _noError(t, 'settings');
        _checkWords('settings', syria: !riyal);
        // The owner's extra tools are the owner's only.
        expect(find.byKey(const ValueKey('group_extra')), findsNothing);
        expect(_issues, isEmpty, reason: _issues.join('\n'));
      });
    }
  }

  group('link pages (المعرض الحي، الألبوم الخاص)', () {
    Future<void> open(WidgetTester t, Map<String, Object?> page) async {
      t.view.physicalSize = const Size(1280, 720);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final shop = ShopConfig.fromJson('al_joud', _json, dir: 'shops/dar_dahab');
      await t.pumpWidget(ShowApp(shop: shop, token: 'ABCDEF', source: ShowSource(page: (_) async => page, photo: (_) async => throw StateError('no photo'))));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 300));
      }
    }

    Map<String, Object?> album([String? currency]) => {
      'kind': 'album', 'shop': 'مجوهرات الجود', 'customer': 'أم ريان', 'seconds': 10, 'currency': ?currency,
      'pieces': [{'name': 'خاتم الندى', 'category': 'ring', 'karat': 21, 'weight': 4.2, 'price': 77700, 'photo': 'x/y.webp'}],
    };

    testWidgets('lira from a Syrian-market shop, riyals from an older server, never a dollar sign on riyals', (t) async {
      await open(t, album('SYP'));
      expect(find.text('77,700 ل.س'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await open(t, album());
      expect(find.text('77,700 ر.س'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await open(t, {...album('SYP'), 'kind': 'tv'});
      expect(find.byType(ShowScreen), findsOneWidget);
      expect(find.text('ل.س'), findsWidgets);
      expect(find.textContaining('جرام'), findsNothing, reason: 'the Syrian market says غرام');
      await t.pumpWidget(const SizedBox());
    });
  });
}
