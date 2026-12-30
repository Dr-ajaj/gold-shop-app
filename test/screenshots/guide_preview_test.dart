/// Pictures for the customer's user guide of مجوهرات الجود (shops/al_joud):
/// every screen of the app, in the shop's dark palette, on neutral sample data
/// (no real names). Skipped in the normal run; generate with:
///
///   dart tool/shop_identity.dart al_joud   (the shop's pictures in the app; undo with git checkout)
///   PREVIEW_DIR=/home/claude/guide-dark flutter test --run-skipped --tags screenshots test/screenshots/guide_preview_test.dart
@Tags(['screenshots'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show ByteData, FontLoader, Uint8List;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/app/app.dart';
import 'package:gold_shop_app/app/router.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/gold_logo.dart';
import 'package:gold_shop_app/data/avatar/avatar_shrink.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/prices/live_prices_service.dart';
import 'package:gold_shop_app/features/install/install_hint.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/data/update_service.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:gold_shop_app/features/tools/price_alert_strip.dart';
import 'package:gold_shop_app/features/diamond/price_board.dart';
import 'package:material_ui/material_ui.dart';

import '../features/saudi/app_harness.dart' show loadFonts;

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await t.pump(const Duration(milliseconds: 500));
  }
}

const _shot = ValueKey('screenshotRoot');
const _phone = Size(390, 844);

class _NoFreeBuild implements FreeVersionService {
  @override
  bool get supported => false;
  @override
  Future<FreeExpiry?> expiry() async => null;
  @override
  Future<bool> renew() async => false;
}

/// The prices as a Syrian shop on the authority sees them: the official lira
/// grams of 24, 21 and 18 in, so no backup notice shows.
class _OfficialLira implements PricesService {
  _OfficialLira(this.inner);
  final PricesService inner;
  PricesState _patch(PricesState s) {
    final fx = s.fx;
    if (fx == null) return s;
    double r(double v) => (v / 5).roundToDouble() * 5;
    return s.copyWith(
      gold: {
        for (final MapEntry(key: k, value: p) in s.gold.entries)
          k: const {24, 21, 18}.contains(k) ? KaratPrice(usdBuy: p.usdBuy, usdSell: p.usdSell, sypBuy: r(p.usdBuy * fx.buy), sypSell: r(p.usdSell * fx.sell)) : p,
      },
    );
  }

  @override
  PricesState get current => _patch(inner.current);
  @override
  Stream<PricesState> watch() => inner.watch().map(_patch);
  @override
  Future<void> refresh() async {}
  @override
  Future<void> setManual({Map<int, KaratPrice>? gold, FxRate? fx}) => inner.setManual(gold: gold, fx: fx);
  @override
  Future<void> clearManual() => inner.clearManual();
  @override
  void marketChanged() => inner.marketChanged();
}

void main() {
  final out = Platform.environment['PREVIEW_DIR'] ?? '/home/claude/guide-dark';
  final only = Platform.environment['GUIDE_ONLY'];
  final json = (jsonDecode(File('shops/al_joud/shop.json').readAsStringSync()) as Map).cast<String, Object?>();
  final shop = ShopConfig.fromJson('al_joud', json, dir: 'shops/al_joud');

  Uint8List? avatar;
  setUpAll(() async {
    Directory(out).createSync(recursive: true);
    avatar = await shrinkAvatar(File('shops/al_joud/app_icon.png').readAsBytesSync());
    await loadFonts();
    const plex = ['assets/fonts/IBMPlexSansArabic-Regular.ttf', 'assets/fonts/IBMPlexSansArabic-Medium.ttf', 'assets/fonts/IBMPlexSansArabic-Bold.ttf'];
    for (final f in ['sans-serif', 'system-ui', 'Segoe UI', 'Arial', 'Noto Sans', 'Noto Sans Arabic', '.SF UI Text', 'Helvetica']) {
      final l = FontLoader(f);
      for (final p in plex) {
        l.addFont(File(p).readAsBytes().then(ByteData.sublistView));
      }
      await l.load();
    }
    final sym = FontLoader(AppFonts.symbols)..addFont(File('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf').readAsBytes().then(ByteData.sublistView));
    await sym.load();
  });

  Future<void> save(WidgetTester t, String name) async {
    await t.runAsync(() async {
      for (final e in find.byType(Image).evaluate().toList()) {
        try {
          await precacheImage((e.widget as Image).image, e);
        } catch (_) {}
      }
    });
    await _settle(t);
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(_shot));
    await t.runAsync(() async {
      final ui.Image image = await boundary.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      image.dispose();
    });
  }

  /// The sample shop: neutral Syrian sample names only.
  FakeBackend backend({Role? role = Role.owner}) {
    final now = DateTime.now();
    final shift = DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(2026, 11, 5)).inDays;
    final f = FakeBackend(clock: const SystemClock(), shiftDays: shift, openTools: true, signedInAs: role);
    f.branches = null;
    f.pieces.seed();
    f.diamond.seed();
    const names = [('أبو ياسر', '0933214567'), ('أم علي', '0944239876'), ('أبو حسن', '0955894321'), ('أم نزار', '0936547890')];
    for (final (i, (name, phone)) in names.indexed) {
      final c = f.customersT['d$i'];
      if (c != null) f.customersT['d$i'] = c.copyWith(name: name, phone: phone);
    }
    for (final (id, name) in [('w1', 'ورشة الصاغة'), ('w2', 'ورشة النور')]) {
      final w = f.workshopsT[id];
      if (w != null) f.workshopsT[id] = w.copyWith(name: name);
    }
    for (final o in f.ordersT.values.toList()) {
      if (o.title.contains('سارة')) f.ordersT[o.id] = o.copyWith(title: 'سنسال باسم محفور');
    }
    for (final (id, name) in [('m1', 'البائع'), ('m2', 'المحاسب')]) {
      final m = f.membersT[id];
      if (m != null) f.membersT[id] = Member(id: m.id, email: m.email, role: m.role, userId: m.userId, displayName: name, createdAt: m.createdAt);
    }
    final until = f.clock.now().add(const Duration(days: 6));
    final ymd = '${until.year}-${until.month.toString().padLeft(2, '0')}-${until.day.toString().padLeft(2, '0')}';
    f.license.set(
      LicenseState(
        info: LicenseInfo(type: LicenseType.until, until: ymd, plan: 'trial'),
        checkedAt: f.clock.now(),
      ),
    );
    f.whatsNew.seedForDemo([const WhatsNewItem(version: '1.3.42', build: 56, titleAr: 'فاتورة بتصميم كلاسيكي وشكر بالعربية والإنجليزية، وصورة للحساب، وطلب الموافقة على جهاز جديد من الدعم')]);
    return f;
  }

  Future<FakeBackend> pump(WidgetTester t, {Size size = _phone, FakeBackend? b, Role? role = Role.owner, SupportConsentService? consent, bool official = false}) async {
    HomeShop.saudi = shop.saudiBase;
    HomeShop.country = shop.country;
    Terms.saudi = HomeShop.saudiByDefault;
    AppMarket.current = Market.syria;
    AppFonts.browser = true;
    AppThemeChoice.dark.value = Platform.environment['GUIDE_LIGHT'] != '1';
    addTearDown(() {
      AppFonts.browser = false;
      AppThemeChoice.dark.value = false;
      HomeShop.saudi = Terms.saudi = false;
      HomeShop.country = '';
      AppMarket.current = Market.syria;
    });
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    if (size.width < 600 || size.height < 600) {
      t.view.padding = const FakeViewPadding(top: 48);
      t.view.viewPadding = const FakeViewPadding(top: 48);
    }
    addTearDown(t.view.reset);
    final f = b ?? backend(role: role);
    final live = LivePricesService(settings: f.settings, snapshots: f.priceSnapshots, clock: f.clock, fetch: (_) async => '');
    final PricesService prices = official ? _OfficialLira(live) : live;
    // The account picture (the shop's logo) on every screen.
    final uid = f.auth.current.user?.id;
    if (uid != null && avatar != null) await t.runAsync(() => f.avatars.save(uid, avatar!));
    await t.pumpWidget(
      RepaintBoundary(
        key: _shot,
        child: ProviderScope(
          overrides: [
            shopConfigProvider.overrideWithValue(shop),
            priceAlertHitsProvider.overrideWithValue(const []),
            lockStoreProvider.overrideWithValue(InMemoryLockStore()),
            appVersionProvider.overrideWithValue('1.3.42'),
            updateCheckerProvider.overrideWithValue(UpdateChecker(fetch: (_) async => throw const SocketException('offline'))),
            dataBackendProvider.overrideWithValue(DataBackend.fake(f, prices: prices)),
            freeVersionServiceProvider.overrideWithValue(_NoFreeBuild()),
            if (consent != null) supportConsentProvider.overrideWithValue(consent),
          ],
          child: MediaQuery.fromView(
            view: t.view,
            child: Builder(
              builder: (c) => MediaQuery(
                data: MediaQuery.of(c).copyWith(disableAnimations: true),
                child: GoldShopApp(router: buildRouter(auth: f.auth)),
              ),
            ),
          ),
        ),
      ),
    );
    await _settle(t);
    return f;
  }

  void shotTest(String name, Future<void> Function(WidgetTester t) body) {
    if (only != null && !name.contains(only)) return;
    testWidgets(name, body);
  }

  Future<void> tab(WidgetTester t, String label) async {
    await t.tap(find.text(label).last);
    await _settle(t);
  }

  Future<void> openGroup(WidgetTester t, String id) async {
    for (final e in find.byKey(ValueKey('groupHeader_$id')).evaluate().toList()) {
      (e.widget as GestureDetector).onTap!();
    }
    await _settle(t);
  }

  Future<void> row(WidgetTester t, String title) async {
    final f = find.byKey(ValueKey('row_$title'));
    await t.ensureVisible(f.first);
    await t.pump();
    await t.tap(f.first, warnIfMissed: false);
    await _settle(t);
  }

  const tall = Size(390, 2000);

  // ---------------------------------------------------------------- sign-in
  shotTest('login', (t) async {
    await pump(t, role: null);
    await save(t, 'login');
    final email = find.text('الدخول بالإيميل');
    if (email.evaluate().isNotEmpty) {
      await t.tap(email.first);
      await _settle(t);
      await save(t, 'login_email');
    }
  });

  // ---------------------------------------------------------------- home
  shotTest('home', (t) async {
    await pump(t, size: tall);
    await save(t, 'home_tall');
    await t.tap(find.text('شهري').first);
    await _settle(t);
    await save(t, 'home_month_tall');
  });
  shotTest('home phone', (t) async {
    await pump(t);
    await save(t, 'home_phone');
    final net = find.byKey(const ValueKey('periodNet'));
    if (net.evaluate().isNotEmpty) {
      await t.tap(net.first);
      await _settle(t);
      await save(t, 'month_summary');
    }
  });
  shotTest('karat pick', (t) async {
    await pump(t);
    final pill = find.textContaining('عيار 21');
    await t.tap(pill.first);
    await _settle(t);
    await save(t, 'karat_pick');
  });
  shotTest('price edit', (t) async {
    await pump(t);
    await t.tap(find.byIcon(Icons.edit_outlined).first, warnIfMissed: false);
    await _settle(t);
    await save(t, 'price_edit');
  });
  shotTest('sale form', (t) async {
    await pump(t, size: tall);
    await t.tap(find.text('+ بيع جديد').first);
    await _settle(t);
    await save(t, 'sale_form_tall');
  });
  shotTest('purchase', (t) async {
    await pump(t, size: tall);
    await t.tap(find.text('شراء').first);
    await _settle(t);
    await save(t, 'purchase_tall');
  });
  shotTest('exchange', (t) async {
    await pump(t, size: tall);
    await t.tap(find.text('تبديل').first);
    await _settle(t);
    await save(t, 'exchange_tall');
  });

  // ---------------------------------------------------------------- other tabs
  for (final (name, label) in [('reports', 'التقارير'), ('customers', 'الزبائن'), ('workshop', 'الورشة'), ('settings', 'الإعدادات')]) {
    shotTest('tab $name', (t) async {
      await pump(t, size: tall);
      await tab(t, label);
      await save(t, '${name}_tall');
    });
  }

  // ---------------------------------------------------------------- settings groups
  for (final g in ['tools', 'extra', 'team', 'app']) {
    shotTest('group $g', (t) async {
      await pump(t, size: tall);
      await tab(t, 'الإعدادات');
      await openGroup(t, g);
      await save(t, 'group_${g}_tall');
    });
  }

  // ---------------------------------------------------------------- every settings row
  const rows = {
    'tools': ['لوحة المالك', 'الأفرع', 'المخزون', 'المعروضات', 'المصاريف', 'إغلاق الصندوق اليومي', 'حاسبة زكاة الذهب'],
    'extra': ['دراسة الجدوى', 'ملخص اليوم', 'قيمة ذهبك الآن', 'ذهب التعويض', 'القطع الراكدة', 'تنبيه السعر', 'مناسباتك', 'المعرض الحي', 'الألبوم الخاص', 'مبيعات المواسم'],
    'team': ['الأمان', 'الموظفون', 'سجل النشاط', 'راسل الدعم'],
    'app': ['العملة', 'الأسعار ومصدرها', 'مساحة السيرفر', 'حول التطبيق'],
  };
  for (final MapEntry(key: g, value: titles) in rows.entries) {
    for (final (i, title) in titles.indexed) {
      shotTest('row $g $i', (t) async {
        await pump(t, size: tall);
        await tab(t, 'الإعدادات');
        await openGroup(t, g);
        if (find.byKey(ValueKey('row_$title')).evaluate().isEmpty) {
          File('$out/missing_${g}_$i.txt').writeAsStringSync(title);
          return;
        }
        await row(t, title);
        await save(t, 'page_${g}_${i}_tall');
      });
    }
  }

  // ---------------------------------------------------------------- support
  shotTest('consent prompt', (t) async {
    await pump(
      t,
      consent: FakeSupportConsent(
        initial: const SupportConsentState(on: true, ask: SupportAsk(id: 'r1')),
      ),
    );
    await save(t, 'consent_prompt');
    await t.pumpWidget(const SizedBox());
  });
  shotTest('consent pause', (t) async {
    await pump(t, consent: FakeSupportConsent(initial: const SupportConsentState(on: true, paused: true)));
    await save(t, 'consent_pause');
    await t.pumpWidget(const SizedBox());
  });

  // ---------------------------------------------------------------- big screens
  shotTest('desktop', (t) async {
    await pump(t, size: const Size(1280, 800));
    await save(t, 'desktop_home');
  });
  shotTest('tablet', (t) async {
    await pump(t, size: const Size(1024, 768));
    await save(t, 'tablet_home');
  });
  shotTest('land', (t) async {
    await pump(t, size: const Size(915, 412));
    await save(t, 'land_home');
  });

  // ---------------------------------------------------------------- install notice
  for (final (name, target) in [('android', InstallTarget.android), ('iphone', InstallTarget.iphone), ('desktop', InstallTarget.desktop)]) {
    shotTest('install $name', (t) async {
      await pump(t);
      await t.pumpWidget(const SizedBox());
      await pump(t);
      // The notice over the home screen, as the web app shows it.
      final card = InstallHintCard(target: target, onOpen: () {}, onNever: () {});
      final nav = find.byType(Navigator).first;
      final ctx = t.element(nav);
      showDialog<void>(
        context: ctx,
        builder: (_) => Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Material(type: MaterialType.transparency, child: card),
          ),
        ),
      );
      await _settle(t);
      await save(t, 'install_$name');
    });
  }

  // ---------------------------------------------------------------- more scenes
  Finder seg(String label) => find.descendant(of: find.byWidgetPredicate((w) => w.runtimeType.toString().startsWith('SegControl')), matching: find.text(label));

  shotTest('x purchase', (t) async {
    await pump(t, size: tall);
    await t.tap(seg('شراء').first);
    await _settle(t);
    await save(t, 'purchase_tall');
    final add = find.textContaining('شراء جديد');
    if (add.evaluate().isNotEmpty) {
      await t.tap(add.first);
      await _settle(t);
      await save(t, 'purchase_form_tall');
    }
  });
  shotTest('x header bell', (t) async {
    await pump(t);
    final bell = find.byIcon(Icons.notifications_none_rounded);
    if (bell.evaluate().isEmpty) return;
    await t.tap(bell.first, warnIfMissed: false);
    await _settle(t);
    await save(t, 'whats_new');
  });
  shotTest('x header account', (t) async {
    await pump(t);
    await t.tap(find.text('المالك').first, warnIfMissed: false);
    await _settle(t);
    await save(t, 'account_sheet');
  });
  shotTest('x header date', (t) async {
    await pump(t);
    final d = find.byIcon(Icons.calendar_today_outlined);
    await t.tap(d.evaluate().isNotEmpty ? d.first : find.textContaining('/12').first, warnIfMissed: false);
    await _settle(t);
    await save(t, 'date_pick');
  });
  for (final (i, label) in ['التفصيل', 'التصليح'].indexed) {
    shotTest('x workshop sub $i', (t) async {
      await pump(t, size: tall);
      await tab(t, 'الورشة');
      await t.tap(seg(label).first);
      await _settle(t);
      await save(t, 'workshop_sub${i}_tall');
    });
  }
  for (final k in ['wsAddMove', 'wsAddShop']) {
    shotTest('x workshop $k', (t) async {
      await pump(t, size: tall);
      await tab(t, 'الورشة');
      await t.tap(find.byKey(ValueKey(k)).first);
      await _settle(t);
      await save(t, 'workshop_$k');
    });
  }
  shotTest('x customer add', (t) async {
    await pump(t);
    await tab(t, 'الزبائن');
    await t.tap(find.byKey(const ValueKey('cAdd')).first);
    await _settle(t);
    await save(t, 'customer_add');
  });
  shotTest('x customer detail', (t) async {
    await pump(t, size: tall);
    await tab(t, 'الزبائن');
    await t.tap(find.text('أبو خالد').last);
    await _settle(t);
    await save(t, 'customer_detail_tall');
  });
  shotTest('x piece add', (t) async {
    await pump(t, size: tall);
    await tab(t, 'الإعدادات');
    await openGroup(t, 'tools');
    await row(t, 'المعروضات');
    await t.tap(find.textContaining('إضافة قطعة').first);
    await _settle(t);
    await save(t, 'piece_add_tall');
  });
  shotTest('x sale card', (t) async {
    await pump(t, size: tall);
    await t.tap(find.text('طوق').first);
    await _settle(t);
    await save(t, 'sale_card_tall');
  });
  shotTest('x change password', (t) async {
    await pump(t, size: tall);
    await tab(t, 'الإعدادات');
    await t.tap(find.text('تغيير كلمة السر').first);
    await _settle(t);
    await save(t, 'change_password');
  });
  shotTest('x logout', (t) async {
    await pump(t, size: tall);
    await tab(t, 'الإعدادات');
    await t.tap(find.text('تسجيل الخروج').last);
    await _settle(t);
    await save(t, 'logout_tall');
  });
  for (final (i, title) in ['لوحة المالك', 'الأفرع'].indexed) {
    shotTest('x branches $i', (t) async {
      HomeShop.saudi = true;
      final f = backend();
      final br = BranchStore(f)..seed();
      br.names.updateAll((k, v) => v == 'فرع العليا' ? 'الفرع الرئيسي' : 'فرع السوق');
      for (final (id, name) in [('m-mgr1', 'مدير الفرع الأول'), ('m-mgr2', 'مدير الفرع الثاني')]) {
        final m = f.membersT[id]!;
        f.membersT[id] = Member(id: m.id, email: id == 'm-mgr1' ? 'manager1@example.com' : 'manager2@example.com', role: m.role, userId: m.userId, displayName: name, createdAt: m.createdAt);
      }
      f.branches = br;
      await pump(t, size: tall, b: f);
      await tab(t, 'الإعدادات');
      await openGroup(t, 'tools');
      await save(t, 'branches_group_tall');
      await row(t, title);
      await save(t, 'branches_${i}_tall');
    });
  }
  shotTest('x support chat', (t) async {
    final f = backend()..supportSessions.acceptAfter = null;
    await pump(t, b: f);
    await tab(t, 'الإعدادات');
    await openGroup(t, 'team');
    await row(t, 'راسل الدعم');
    await save(t, 'support_1_request');
    Finder k(String key) => find.byKey(ValueKey(key));
    await t.enterText(k('supSubject'), 'سعر عيار 21 لا يتحدّث');
    await t.tap(k('supRequest'));
    await _settle(t);
    await save(t, 'support_2_waiting');
    f.supportSessions.accept();
    await t.pump(const Duration(seconds: 5));
    await _settle(t);
    final at = f.clock.now();
    f.supportChat.messages.add(SupportMessage(id: 'd0', body: 'أهلاً وسهلاً، معكم الدعم الفني. كيف يمكننا مساعدتكم؟', fromDeveloper: true, at: at));
    await t.pump(const Duration(seconds: 7));
    await _settle(t);
    await t.enterText(k('supText'), 'السلام عليكم، سعر عيار 21 لم يتغيّر منذ الصباح');
    await t.pump();
    await t.tap(k('supSend'));
    await _settle(t);
    f.supportChat.messages
      ..removeLast()
      ..add(SupportMessage(id: 'd1', body: 'شكراً لكم، نراجع مصدر الأسعار الآن ونعود إليكم خلال دقائق.', fromDeveloper: true, at: at));
    await t.pump(const Duration(seconds: 7));
    await _settle(t);
    await save(t, 'support_3_chat');
    f.supportSessions.end();
    await t.pump(const Duration(seconds: 5));
    await _settle(t);
    await save(t, 'support_4_ended');
  });
  shotTest('x desktop folded', (t) async {
    await pump(t, size: const Size(1280, 800));
    final fold = find.byKey(const ValueKey('railFold'));
    if (fold.evaluate().isEmpty) return;
    await t.tap(fold);
    await _settle(t);
    await save(t, 'desktop_folded');
    await t.tap(fold);
    await _settle(t);
  });
  shotTest('x price board', (t) async {
    await t.pumpWidget(const SizedBox());
    // The sample shop's own prices (as the home screen shows them).
    const g = FakeBackend.demoGold, fx = FakeBackend.demoFx;
    double r(double v) => (v / 5).roundToDouble() * 5;
    final board = PriceBoard(
      BoardData(
        gold: {
          for (final k in [24, 22, 21, 18]) k: (r(g[k]!.usdBuy * fx.buy), r(g[k]!.usdSell * fx.sell)),
        },
        at: DateTime(2026, 12, 30, 9, 55),
        logo: GoldLogo(width: 300, maskAsset: shop.logoMaskAsset),
        currency: 'ل.س',
        dark: Platform.environment['GUIDE_LIGHT'] != '1',
        shopName: shop.nameAr,
        lira: true,
        fx: (fx.buy, fx.sell),
        ounce: g[24]!.usdSell * 31.1034768,
      ),
    );
    t.view.physicalSize = const Size(960, 540) * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      RepaintBoundary(
        key: _shot,
        child: ProviderScope(
          overrides: [shopConfigProvider.overrideWithValue(shop)],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildTheme(Platform.environment['GUIDE_LIGHT'] == '1' ? shop.colors : shop.darkColors),
            home: Directionality(textDirection: TextDirection.rtl, child: board),
          ),
        ),
      ),
    );
    await _settle(t);
    await save(t, 'price_board');
    // Where the live chart sits (TradingView cannot run in a test): the guide draws a sample chart there.
    final chart = find.byKey(const ValueKey('boardChart'));
    if (chart.evaluate().isNotEmpty) {
      final r = t.getRect(chart.first);
      File('$out/price_board_chart.json').writeAsStringSync(jsonEncode({'l': r.left * 2, 't': r.top * 2, 'r': r.right * 2, 'b': r.bottom * 2}));
    }
  });

  // ---------------------------------------------------------------- 1.3.42 scenes
  shotTest('x prices page', (t) async {
    await pump(t, size: tall, official: true);
    await tab(t, 'الإعدادات');
    await openGroup(t, 'app');
    await row(t, 'الأسعار ومصدرها');
    await save(t, 'prices_page_tall');
    final how = find.byKey(const ValueKey('prHowH'));
    if (how.evaluate().isNotEmpty) {
      await t.ensureVisible(how.first);
      await t.tap(how.first);
      await _settle(t);
      await save(t, 'prices_how_tall');
    }
  });
  shotTest('x device pending', (t) async {
    final f = await pump(t, role: Role.sales);
    f.auth.publish(const AuthState(AuthStatus.blocked, email: 'employee@example.com', deviceState: 'pending'));
    await _settle(t);
    await save(t, 'device_pending');
    final note = find.byKey(const ValueKey('deviceHelpNote'));
    if (note.evaluate().isNotEmpty) {
      await t.enterText(note, 'موظف جديد، جهاز الكاشير');
      await t.tap(find.byKey(const ValueKey('deviceHelpAsk')));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await save(t, 'device_pending_sent');
    }
    // The blocked session's support watcher disposes twice on teardown (test only).
    final onError = FlutterError.onError;
    FlutterError.onError = (d) {
      if (!d.toString().contains('AppLifecycleListener')) onError?.call(d);
    };
    await t.pumpWidget(const SizedBox());
    FlutterError.onError = onError;
  });
  shotTest('x workshop search', (t) async {
    await pump(t, size: tall);
    await tab(t, 'الورشة');
    final s = find.byKey(const ValueKey('wsSearchOpen'));
    if (s.evaluate().isEmpty) return;
    await t.tap(s.first);
    await _settle(t);
    await t.enterText(find.byKey(const ValueKey('wsSearch')), 'الصاغة');
    await _settle(t);
    await save(t, 'workshop_search_tall');
  });
  shotTest('x account picture', (t) async {
    await pump(t);
    await t.tap(find.text('المالك').first, warnIfMissed: false);
    await _settle(t);
    final edit = find.byKey(const ValueKey('avatarEdit'));
    if (edit.evaluate().isEmpty) return;
    await t.tap(edit.first);
    await _settle(t);
    await save(t, 'account_picture');
  });
}
