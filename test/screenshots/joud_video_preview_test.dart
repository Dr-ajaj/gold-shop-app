/// Frames of the Al-Joud demo video: one complete sale, start to finish, then
/// its invoice. Each step is one picture (390 × 720 phone at 2.2×) and its tap
/// point goes to taps.json, for the video assembly script.
/// Skipped in the normal run; generate with:
///
///   dart tool/shop_identity.dart al_joud   (the shop's pictures in the app; undo with git checkout)
///   PREVIEW_DIR=/mnt/project-files/aljoud/video/frames flutter test --run-skipped --tags screenshots test/screenshots/joud_video_preview_test.dart
@Tags(['screenshots'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_text_scale.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/prices/live_prices_service.dart';
import 'package:gold_shop_app/features/export/file_delivery.dart';
import 'package:gold_shop_app/features/sales/sales_screen.dart';
import 'package:gold_shop_app/features/sales/widgets/sale_form.dart' show PayLineRow;
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:material_ui/material_ui.dart';

const _dark = <String, String>{};

/// Keeps the shared invoice picture instead of opening the share sheet.
class _KeepInvoice implements FileDelivery {
  _KeepInvoice(this.path);
  final String path;
  @override
  Future<DeliveryResult> deliver({required Uint8List bytes, required String filename, required String mime, String? text, Rect? sharePositionOrigin}) async {
    File(path).writeAsBytesSync(bytes);
    return const DeliveryResult(message: 'تم');
  }
}

Future<void> _loadFonts() async {
  final sdk = File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path;
  final icons = '$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  const plex = ['assets/fonts/IBMPlexSansArabic-Regular.ttf', 'assets/fonts/IBMPlexSansArabic-Medium.ttf', 'assets/fonts/IBMPlexSansArabic-Bold.ttf'];
  final families = <String, List<String>>{
    'IBM Plex Sans Arabic': plex,
    'Noto Naskh Arabic': ['assets/fonts/NotoNaskhArabic-Variable.ttf'],
    'Montserrat': ['assets/fonts/Montserrat-Variable.ttf'],
    AppFonts.symbols: ['/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'],
    for (final f in ['Roboto', 'FlutterTest', 'Ahem', 'sans-serif', 'system-ui', 'Segoe UI', 'Arial', 'Noto Sans', 'Noto Sans Arabic']) f: plex,
    if (File(icons).existsSync()) 'MaterialIcons': [icons],
  };
  for (final e in families.entries) {
    final loader = FontLoader(e.key);
    for (final p in e.value) {
      if (File(p).existsSync()) loader.addFont(File(p).readAsBytes().then(ByteData.sublistView));
    }
    try {
      await loader.load();
    } catch (_) {}
  }
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 3; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await t.pump(const Duration(milliseconds: 500));
  }
}

void main() {
  final out = Platform.environment['PREVIEW_DIR'] ?? '/home/claude/video/frames';
  final json = (jsonDecode(File('shops/al_joud/shop.json').readAsStringSync()) as Map).cast<String, Object?>();
  ShopConfig config(bool dark) => ShopConfig.fromJson('al_joud', {...json, if (dark) 'colors': _dark}, dir: 'shops/al_joud');
  const shot = ValueKey('screenshotRoot');

  setUpAll(() async {
    Directory(out).createSync(recursive: true);
    await _loadFonts();
  });

  Future<void> save(WidgetTester t, String name) async {
    await t.runAsync(() async {
      for (final e in find.byType(Image).evaluate().toList()) {
        await precacheImage((e.widget as Image).image, e);
      }
    });
    await _settle(t);
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(shot));
    await t.runAsync(() async {
      final ui.Image image = await boundary.toImage(pixelRatio: 2.2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      image.dispose();
    });
  }

  Future<FakeBackend> pump(WidgetTester t, Widget home, {required bool dark, Size size = const Size(390, 844), Role? role = Role.owner, bool animate = false, bool usdHint = true, bool seed = false, double? scale, GoldSourcePref? gold, Uint8List? avatar, List<Override> more = const []}) async {
    final shop = config(dark);
    // A Syrian shop on the Saudi base, as main() sets it.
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
    // The day the video is made (2026-12-30), shown on the home and the invoice.
    final b = FakeBackend(clock: FixedDayClock(DateTime(2026, 12, 30, 10, 30)), signedInAs: role, seed: seed, openTools: seed);
    // The shop's tools as the server opens them for مجوهرات الجود (all on).
    b.branches = BranchStore(b);
    b.features.openForDemo({...Features.defaultOpen, Features.workshop, Features.customOrders, Features.repairs, Features.branches, Features.branchTransfer, Features.ownerPanel, Features.displayPieces, Features.priceScreen, ...Features.diamond});
    final until = b.clock.now().add(const Duration(days: 5));
    final ymd = '${until.year}-${until.month.toString().padLeft(2, '0')}-${until.day.toString().padLeft(2, '0')}';
    b.license.set(LicenseState(info: LicenseInfo(type: LicenseType.until, until: ymd, plan: 'trial'), checkedAt: b.clock.now()));
    if (!usdHint) await b.settings.save(b.settings.current.withUsdHint(false));
    if (gold != null) await b.settings.save(b.settings.current.withGoldSource(gold));
    if (avatar != null) await b.avatars.save(b.auth.current.user!.id, avatar);
    // A day of prices for the chart.
    for (var i = 1; i <= 24; i++) {
      final s = 16650.0 - 140 * (i % 7) + 9 * i;
      b.snapshotsT.add(PriceSnapshot(id: 'h$i', takenAt: b.clock.now().subtract(Duration(hours: i)), source: PriceSourceKind.spToday,
          gold: {21: KaratPrice(usdBuy: 90, usdSell: 95, sypBuy: s - 300, sypSell: s)}));
    }
    b.snapshotsT.add(PriceSnapshot(id: 's', takenAt: b.clock.now(), source: PriceSourceKind.spToday,
        gold: const {24: KaratPrice(usdBuy: 102.4, usdSell: 104.1, sypBuy: 18690, sypSell: 19030), 22: KaratPrice(usdBuy: 94, usdSell: 95.4), 21: KaratPrice(usdBuy: 90, usdSell: 95, sypBuy: 16350, sypSell: 16650), 18: KaratPrice(usdBuy: 77, usdSell: 81, sypBuy: 14000, sypSell: 14270)}));
    b.snapshotsT.add(PriceSnapshot(id: 'f', takenAt: b.clock.now(), source: PriceSourceKind.telegram, fx: const FxRate(buy: 110, sell: 112)));
    final theme = buildTheme(shop.colors);
    await t.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: ProviderScope(
          overrides: [
            shopConfigProvider.overrideWithValue(shop),
            dataBackendProvider.overrideWithValue(DataBackend.fake(b)),
            pricesServiceProvider.overrideWithValue(LivePricesService(settings: b.settings, snapshots: b.priceSnapshots, clock: b.clock, fetch: (_) async => '')),
            lockStoreProvider.overrideWithValue(InMemoryLockStore()),
            appVersionProvider.overrideWithValue('1.3.42'),
            ...more,
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: AppFonts.body)),
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: !animate),
              child: Directionality(textDirection: TextDirection.rtl, child: AppTextScale(factor: scale, child: DisplayCurrencyScope(child: child!))),
            ),
            home: home,
          ),
        ),
      ),
    );
    await _settle(t);
    return b;
  }




  testWidgets('one sale, start to finish', (t) async {
    final taps = <String, Object?>{};
    var n = 0;
    Future<void> frame(String name, {Finder? tap}) async {
      n++;
      final id = '${n.toString().padLeft(2, '0')}_$name';
      if (tap != null) {
        final o = t.getCenter(tap);
        taps[id] = [o.dx, o.dy];
      }
      await save(t, id);
    }

    await pump(t, const Scaffold(body: SalesScreen()), dark: false, seed: true, size: const Size(390, 720),
        more: [fileDeliveryProvider.overrideWithValue(_KeepInvoice('$out/invoice.png'))]);
    await frame('home');
    final sell = find.text('+ بيع جديد');
    await Scrollable.ensureVisible(t.element(sell), alignment: .75);
    await _settle(t);
    await frame('home_new_sale', tap: sell);
    await t.tap(sell);
    await _settle(t);
    Finder input(String l) => find.descendant(of: find.byWidgetPredicate((w) => w is Semantics && w.properties.label == l), matching: find.byType(TextField)).first;
    final weight = input('وزن القطعة بالغرام');
    await Scrollable.ensureVisible(t.element(find.text('بيع جديد').last), alignment: .03);
    await _settle(t);
    await frame('form_empty', tap: weight);
    for (final w in ['8', '8.2', '8.25']) {
      await t.enterText(weight, w);
      await _settle(t);
      await frame('weight_$w');
    }
    final row = find.byType(PayLineRow).first;
    await Scrollable.ensureVisible(t.element(row), alignment: .3);
    await _settle(t);
    final cur = find.descendant(of: row, matching: find.text('\$'));
    await frame('pay_line', tap: cur);
    await t.tap(cur);
    await _settle(t);
    final lira = find.text('ل.س').last;
    await frame('currency_menu', tap: lira);
    await t.tap(lira);
    await _settle(t);
    final amount = find.descendant(of: row, matching: find.byType(TextField));
    await frame('pay_lira', tap: amount);
    for (final a in ['140', '14000', '140000']) {
      await t.enterText(amount, a);
      await _settle(t);
      await frame('amount_$a');
    }
    final note = input('اسم أو وصف القطعة');
    await Scrollable.ensureVisible(t.element(note), alignment: .3);
    await _settle(t);
    await frame('piece_empty', tap: note);
    await t.enterText(note, 'خاتم');
    await _settle(t);
    final picker = find.byKey(const ValueKey('customerPicker'));
    await frame('piece_name', tap: picker);
    await t.tap(picker);
    await _settle(t);
    final kh = find.text('أبو خالد').last;
    await frame('customer_sheet', tap: kh);
    await t.tap(kh);
    await _settle(t);
    final saveBtn = find.text('حفظ').last;
    await Scrollable.ensureVisible(t.element(saveBtn), alignment: .85);
    await _settle(t);
    await frame('ready', tap: saveBtn);
    await t.tap(saveBtn);
    await _settle(t);
    await t.pump(const Duration(seconds: 1));
    await _settle(t);
    await Scrollable.ensureVisible(t.element(find.text('+ بيع جديد')), alignment: .3);
    await _settle(t);
    final card = find.text('خاتم').first;
    await frame('saved', tap: card);
    await t.tap(card);
    await _settle(t);
    final send = find.text('إرسال الفاتورة').first;
    await Scrollable.ensureVisible(t.element(send), alignment: .8);
    await _settle(t);
    await frame('sale_card', tap: send);
    await t.tap(send);
    await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 3)));
    await _settle(t);
    await frame('after_send');
    for (final w in find.byType(Semantics).evaluate()) {
      final s = w.widget as Semantics;
      if ((s.properties.label ?? '').startsWith('عملية بيع')) debugPrint('SALE ${s.properties.label}');
    }
    File('$out/taps.json').writeAsStringSync(jsonEncode(taps));
  });
}
