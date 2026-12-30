/// Preview screenshots of the main screens (desktop 1440×900 and phone
/// 390×844) with the bundled fonts, written to `$PREVIEW_DIR` (default
/// /home/claude/previews). Not part of the normal run (tag `screenshots` is
/// skipped in dart_test.yaml); generate with:
///
///   flutter test --run-skipped --tags screenshots test/screenshots
@Tags(['screenshots'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gold_shop_app/app/app.dart';
import 'package:gold_shop_app/app/router.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/settings/pages/employees_page.dart';
import 'package:gold_shop_app/features/admin/admin_screen.dart';
import 'package:gold_shop_app/features/auth/login_screen.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart' show MemoryStore;
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';
import 'package:gold_shop_app/features/sales/sales_screen.dart';
import 'package:gold_shop_app/features/settings/widgets/write_lock_banner.dart';
import 'package:gold_shop_app/features/storage/storage_banner.dart';
import 'package:gold_shop_app/features/storage/storage_page.dart';
import 'package:gold_shop_app/features/support_chat/support_chat_page.dart';
import 'package:gold_shop_app/features/settings/data/app_lock.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/data/update_service.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:gold_shop_app/features/settings/settings_screen.dart';
import 'package:gold_shop_app/features/settings/data/app_updater.dart';
import 'package:gold_shop_app/features/settings/updater_providers.dart';
import 'package:gold_shop_app/core/widgets/header_chips.dart' as hdr;
import 'package:gold_shop_app/core/widgets/number_mask.dart';

const _desktop = Size(1440, 900);
const _phone = Size(390, 844);

Future<void> _loadFonts() async {
  Future<ByteData> f(String p) async => ByteData.sublistView(await File(p).readAsBytes());
  final sdk = File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path; // …/flutter
  final icons = '$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  final families = <String, List<String>>{
    'IBM Plex Sans Arabic': [
      'assets/fonts/IBMPlexSansArabic-Regular.ttf',
      'assets/fonts/IBMPlexSansArabic-Medium.ttf',
      'assets/fonts/IBMPlexSansArabic-Bold.ttf',
    ],
    'Noto Naskh Arabic': ['assets/fonts/NotoNaskhArabic-Variable.ttf'],
    'Montserrat': ['assets/fonts/Montserrat-Variable.ttf'],
    // The ★ of «وضع الخصوصية» (AppFonts.symbols; phones use their system
    // symbol font).
    AppFonts.symbols: ['/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf', '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf'],
    // Text without a family uses the platform font on devices (Roboto /
    // system Arabic); the test default (FlutterTest) has no glyphs, so stand
    // in with the bundled Arabic font.
    for (final family in ['Roboto', 'FlutterTest'])
      family: [
        'assets/fonts/IBMPlexSansArabic-Regular.ttf',
        'assets/fonts/IBMPlexSansArabic-Medium.ttf',
        'assets/fonts/IBMPlexSansArabic-Bold.ttf',
      ],
    if (File(icons).existsSync()) 'MaterialIcons': [icons],
  };
  for (final e in families.entries) {
    final loader = FontLoader(e.key);
    for (final p in e.value) {
      if (File(p).existsSync()) loader.addFont(f(p));
    }
    try {
      await loader.load();
    } catch (_) {
      // Still produce images without the font.
    }
  }
}

void main() {
  final out = Platform.environment['PREVIEW_DIR'] ?? '/home/claude/previews';
  final shop = ShopConfig.fromJson(
    'dar_dahab',
    (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>(),
  );
  const shot = ValueKey('screenshotRoot');

  setUpAll(() async {
    Directory(out).createSync(recursive: true);
    await _loadFonts();
  });

  Future<void> pumpApp(WidgetTester tester, Size size, {FakeBackend? backend, bool disableAnimations = true}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fake = backend ?? FakeBackend(signedInAs: Role.owner);
    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: ProviderScope(
          overrides: [
            shopConfigProvider.overrideWithValue(shop),
            lockStoreProvider.overrideWithValue(InMemoryLockStore()),
            biometricProvider.overrideWithValue(_NoBiometric()),
            appVersionProvider.overrideWithValue('1.2.6'),
            // Offline: the forced-update gate fails open.
            updateCheckerProvider.overrideWithValue(UpdateChecker(fetch: (_) async => throw const SocketException('offline'))),
            dataBackendProvider.overrideWithValue(DataBackend.fake(fake)),
          ],
          child: MediaQuery(
            // No logo shimmer: a still frame.
            data: MediaQueryData(size: size, disableAnimations: disableAnimations),
            child: GoldShopApp(router: buildRouter(auth: fake.auth)),
          ),
        ),
      ),
    );
    await _settle(tester);
  }

  Future<void> save(WidgetTester tester, String name) async {
    await _settle(tester);
    final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(shot));
    await tester.runAsync(() async {
      final ui.Image image = await boundary.toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      image.dispose();
    });
  }

  Future<void> goTab(WidgetTester tester, String label) async {
    await tester.tap(find.text(label).last);
    await _settle(tester);
  }

  // v1.2.9 write lock: what the user sees when a sale is refused (11 days
  // offline). The real banner + sales screen; text without a font family is
  // drawn with the bundled Arabic font (the test engine cannot stand in for
  // the phone's system font the way the screens above try to).
  testWidgets('write lock refusal', (tester) async {
    tester.view.physicalSize = _phone;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final clock = _ShiftClock(DateTime(2026, 11, 5, 10));
    final lock = WriteLock(store: MemoryStore(), clock: clock, currentBuild: 13);
    await tester.runAsync(lock.load);
    clock.shift = const Duration(days: 11);
    final fake = FakeBackend(signedInAs: Role.owner)..writeLock = lock;
    final theme = buildTheme(shop.colors);
    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: ProviderScope(
          overrides: [
            shopConfigProvider.overrideWithValue(shop),
            dataBackendProvider.overrideWithValue(DataBackend.fake(fake)),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: AppFonts.body)),
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: WriteLockBanner(child: w!)),
            home: const MediaQuery(
              data: MediaQueryData(size: _phone, disableAnimations: true),
              child: Scaffold(body: SalesScreen()),
            ),
          ),
        ),
      ),
    );
    await _settle(tester);
    final c = ProviderScope.containerOf(tester.element(find.byType(SalesScreen)));
    c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
    await _settle(tester);
    final inputs = find.byType(TextField);
    await tester.enterText(inputs.at(0), '110.5');
    await tester.enterText(inputs.at(1), '4.31');
    await tester.enterText(inputs.at(2), '535');
    await tester.pump();
    final saveBtn = find.text('حفظ').last;
    await tester.ensureVisible(saveBtn);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(saveBtn);
    await _settle(tester);
    await tester.ensureVisible(saveBtn);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -260));
    await _settle(tester);
    await save(tester, 'lock_v129');
  });

  // 2026-12-09: developer removed from the shop's Supabase → read-only.
  testWidgets('display currency', (tester) async {
    await pumpApp(tester, _phone);
    final c = ProviderScope.containerOf(tester.element(find.byType(GoldShopApp)));
    final p = c.read(shopSettingsProvider).value ?? const ShopSettings();
    await c.read(settingsRepoProvider).save(p.withDisplayCurrency(DisplayCurrency.sar));
    await _settle(tester);
    await goTab(tester, 'الزبائن');
    await save(tester, 'cur_1_customers_sar');
    await goTab(tester, 'الإعدادات');
    await tester.tap(find.byKey(const ValueKey('groupHeader_app')));
    await _settle(tester);
    await tester.tap(find.text('الأسعار ومصدرها'));
    await _settle(tester);
    final card = find.byKey(const ValueKey('prDisplayCurrency'));
    await tester.ensureVisible(card);
    await _settle(tester);
    await save(tester, 'cur_2_settings_sar');
  });

  testWidgets('multi piece sale', (tester) async {
    tester.view.physicalSize = const Size(390, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final theme = buildTheme(shop.colors);
    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: ProviderScope(
          overrides: [
            shopConfigProvider.overrideWithValue(shop),
            dataBackendProvider.overrideWithValue(DataBackend.fake(FakeBackend(signedInAs: Role.owner))),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: AppFonts.body)),
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: w!),
            home: const MediaQuery(
              data: MediaQueryData(size: Size(390, 1500), disableAnimations: true),
              child: Scaffold(body: SalesScreen()),
            ),
          ),
        ),
      ),
    );
    await _settle(tester);
    final c = ProviderScope.containerOf(tester.element(find.byType(SalesScreen)));
    c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
    await _settle(tester);
    final inputs = find.byType(TextField);
    await tester.enterText(inputs.at(0), '110.5');
    await tester.enterText(inputs.at(1), '4.31');
    await tester.enterText(inputs.at(2), '535');
    await tester.pump();
    final add = find.byKey(const ValueKey('saleAddPiece'));
    await tester.ensureVisible(add);
    await _settle(tester);
    await tester.tap(add);
    await _settle(tester);
    await tester.enterText(find.byType(TextField).at(1), '2.15');
    await tester.pump();
    await tester.tap(add);
    await _settle(tester);
    await tester.enterText(find.byType(TextField).at(1), '6.2');
    await tester.enterText(find.byType(TextField).at(2), '1400');
    await tester.pump();
    await tester.ensureVisible(add);
    await _settle(tester);
    await save(tester, 'multi_1_basket');
    final saveBtn = find.text('حفظ').last;
    await tester.ensureVisible(saveBtn);
    await tester.tap(saveBtn);
    await _settle(tester);
    await tester.pump(const Duration(seconds: 4));
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
    await _settle(tester);
    await save(tester, 'multi_2_invoice_choice');
  });


  testWidgets('dev access lock refusal', (tester) async {
    tester.view.physicalSize = _phone;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final clock = _ShiftClock(DateTime(2026, 11, 5, 10));
    final lock = WriteLock(store: MemoryStore(), clock: clock, currentBuild: 13, hubEnabled: true);
    await tester.runAsync(lock.load);
    await tester.runAsync(() => lock.markHub(locked: true));
    final fake = FakeBackend(signedInAs: Role.owner)..writeLock = lock;
    final theme = buildTheme(shop.colors);
    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: ProviderScope(
          overrides: [
            shopConfigProvider.overrideWithValue(shop),
            dataBackendProvider.overrideWithValue(DataBackend.fake(fake)),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: AppFonts.body)),
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: WriteLockBanner(child: w!)),
            home: const MediaQuery(
              data: MediaQueryData(size: _phone, disableAnimations: true),
              child: Scaffold(body: SalesScreen()),
            ),
          ),
        ),
      ),
    );
    await _settle(tester);
    final c = ProviderScope.containerOf(tester.element(find.byType(SalesScreen)));
    c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
    await _settle(tester);
    final inputs = find.byType(TextField);
    await tester.enterText(inputs.at(0), '110.5');
    await tester.enterText(inputs.at(1), '4.31');
    await tester.enterText(inputs.at(2), '535');
    await tester.pump();
    final saveBtn = find.text('حفظ').last;
    await tester.ensureVisible(saveBtn);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(saveBtn);
    await _settle(tester);
    await tester.ensureVisible(saveBtn);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -260));
    await _settle(tester);
    await save(tester, 'lock_dev_access');
  });

  // Seasonal theme «ثيم الكريسماس ❄» switched on by the developer: home
  // screen of the owner (phone / desktop) and the developer's «الثيمات» card.
  // (Phone at 412 wide: chip text without a font family is drawn with the
  // test engine's square glyphs, far wider than on a device.)
  for (final (name, size) in [('phone', const Size(412, 892)), ('desktop', _desktop)]) {
    testWidgets('winter $name', (tester) async {
      final fake = FakeBackend(signedInAs: Role.owner);
      await fake.seasonalTheme.setActive('winter');
      await pumpApp(tester, size, backend: fake, disableAnimations: false);
      await save(tester, 'winter_$name');
    });
  }

  testWidgets('winter developer panel', (tester) async {
    final fake = FakeBackend()..auth.signInAsDeveloper();
    await fake.admin.setTheme(FakeAdminRepository.shopId, 'winter');
    await pumpApp(tester, _phone, backend: fake, disableAnimations: false);
    final card = find.byKey(const ValueKey('themesCard'));
    await tester.ensureVisible(card);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -120));
    await _settle(tester);
    await save(tester, 'winter_devpanel');
  });

  // Developer «المتصلين» card (desktop).
  testWidgets('presence card desktop', (tester) async {
    final fake = FakeBackend()..auth.signInAsDeveloper();
    final t0 = fake.clock.now();
    fake.admin.lastSeen['samer@dardahab.com'] = (at: t0.subtract(const Duration(minutes: 1)), build: 14, platform: 'windows');
    fake.admin.pending.add(PendingUser(id: 'p1', email: 'new.staff@gmail.com', createdAt: t0));
    fake.admin.lastSeen['new.staff@gmail.com'] = (at: t0.subtract(const Duration(hours: 3)), build: 13, platform: 'android');
    final first = fake.membersT.values.first.email;
    if (first != 'samer@dardahab.com') {
      fake.admin.lastSeen[first.toLowerCase()] = (at: t0.subtract(const Duration(days: 2)), build: 14, platform: 'ios');
    }
    // Own pump: unstyled Text has no family here (squares in this harness),
    // so the body font is set on the text theme for a readable preview.
    tester.view.physicalSize = _desktop;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final theme = buildTheme(shop.colors);
    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: ProviderScope(
          overrides: [
            shopConfigProvider.overrideWithValue(shop),
            lockStoreProvider.overrideWithValue(InMemoryLockStore()),
            dataBackendProvider.overrideWithValue(DataBackend.fake(fake)),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: AppFonts.body)),
            locale: const Locale('ar'),
            builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: w!),
            home: const AdminScreen(),
          ),
        ),
      ),
    );
    await _settle(tester);
    await tester.tap(find.text('المتصلين'));
    await _settle(tester);
    await save(tester, 'presence_card');
  });

  // Developer «تغيير كلمة السر» dialog over the الموظفون tab (desktop).
  testWidgets('developer set password dialog', (tester) async {
    final fake = FakeBackend()..auth.signInAsDeveloper();
    fake.admin.unconfirmed.add(UnconfirmedUser(id: 'u9', email: 'new.staff@gmail.com', createdAt: fake.clock.now()));
    tester.view.physicalSize = _desktop;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final theme = buildTheme(shop.colors);
    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: ProviderScope(
          overrides: [
            shopConfigProvider.overrideWithValue(shop),
            lockStoreProvider.overrideWithValue(InMemoryLockStore()),
            dataBackendProvider.overrideWithValue(DataBackend.fake(fake)),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: AppFonts.body)),
            locale: const Locale('ar'),
            builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: w!),
            home: const AdminScreen(),
          ),
        ),
      ),
    );
    await _settle(tester);
    await tester.tap(find.text('الموظفون'));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('acctMenu_u9')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('acctPw_u9')));
    await _settle(tester);
    await tester.enterText(find.byKey(const ValueKey('pwNew')), 'Dahab2026');
    await tester.enterText(find.byKey(const ValueKey('pwRepeat')), 'Dahab2026');
    await tester.tap(find.byKey(const ValueKey('pwConfirmEmail')));
    FocusManager.instance.primaryFocus?.unfocus();
    await save(tester, 'dev_password');
  });

  // One-tap updater: developer «مهلة» running, so the newer build shows as a
  // dot on الإعدادات + a header chip instead of the forced gate.
  Future<void> pumpUpdate(WidgetTester tester, Size size, UpdatePlatform platform, {UpdateDownloader? downloader}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fake = FakeBackend(signedInAs: Role.owner);
    final lock = WriteLock(store: MemoryStore(), clock: fake.clock, currentBuild: 13);
    await tester.runAsync(() async {
      await lock.load();
      await lock.setGrace(fake.clock.now().add(const Duration(days: 3)));
    });
    fake.writeLock = lock;
    const manifest =
        '{"version":"1.3.0","build":14,"page_url":"https://dr-ajaj.github.io/dardahab/","platforms":{'
        '"android":{"display_version":"1.3.0","build":14,"url":"https://dr-ajaj.github.io/dardahab/dl/dar_dahab-1.3.0.apk","size":71713099},'
        '"windows":{"display_version":"1.3.0","build":14,"installer_url":"https://dr-ajaj.github.io/dardahab/dl/dar_dahab-1.3.0-setup.exe","size":15381551}}}';
    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: ProviderScope(
          overrides: [
            shopConfigProvider.overrideWithValue(shop),
            lockStoreProvider.overrideWithValue(InMemoryLockStore()),
            biometricProvider.overrideWithValue(_NoBiometric()),
            appVersionProvider.overrideWithValue('1.2.9'),
            appBuildProvider.overrideWithValue(13),
            updateCheckerProvider.overrideWithValue(UpdateChecker(platformKey: platform.name, fetch: (_) async => manifest)),
            updatePlatformProvider.overrideWithValue(platform),
            if (downloader != null) updateDownloaderProvider.overrideWithValue(downloader),
            updatePlatformOpsProvider.overrideWithValue(_ShotOps()),
            // Android / Windows: no free-build (iOS) badge in the header.
            hdr.freeExpiryProvider.overrideWith((ref) async => null),
            dataBackendProvider.overrideWithValue(DataBackend.fake(fake)),
          ],
          child: MediaQuery(
            data: MediaQueryData(size: size, disableAnimations: true),
            child: GoldShopApp(router: buildRouter(auth: fake.auth)),
          ),
        ),
      ),
    );
    await _settle(tester);
  }

  testWidgets('updater phone', (tester) async {
    await pumpUpdate(tester, _phone, UpdatePlatform.android);
    await save(tester, '_updater_home');
    await tester.tap(find.byKey(const ValueKey('updateChip')));
    await _settle(tester);
    await save(tester, '_updater_sheet');
  });

  testWidgets('updater desktop', (tester) async {
    await pumpUpdate(tester, _desktop, UpdatePlatform.windows, downloader: _HeldDownloader(.45));
    await tester.tap(find.byKey(const ValueKey('updateChip')));
    await _settle(tester);
    await tester.tap(find.text('حدّث'));
    await _settle(tester);
    await save(tester, 'updater_desktop');
  });

  /// Two frames side by side in one PNG (with a thin gap).
  Future<void> saveSideBySide(WidgetTester tester, String name, List<ui.Image> frames) async {
    await tester.runAsync(() async {
      const gap = 24.0;
      final w = frames.fold<double>(0, (a, f) => a + f.width) + gap * (frames.length - 1);
      final h = frames.map((f) => f.height).reduce((a, b) => a > b ? a : b).toDouble();
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec)..drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = const Color(0xFF111111));
      var x = 0.0;
      for (final f in frames) {
        canvas.drawImage(f, Offset(x, 0), Paint());
        x += f.width + gap;
      }
      final img = await rec.endRecording().toImage(w.round(), h.round());
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File('$out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      img.dispose();
      for (final f in frames) {
        f.dispose();
      }
    });
  }

  Future<ui.Image> grab(WidgetTester tester) async {
    await _settle(tester);
    final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(shot));
    return (await tester.runAsync(() => boundary.toImage()))!;
  }

  // v1.3.2: eye button on the password field (login form, phone): hidden | shown.
  testWidgets('password eye', (tester) async {
    // The login screen in a plain MaterialApp whose theme names the body font
    // explicitly (the test engine draws family-less text as boxes); the
    // app's own theme is unchanged.
    tester.view.physicalSize = _phone;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final base = buildTheme(shop.colors);
    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: ProviderScope(
          overrides: [
            shopConfigProvider.overrideWithValue(shop),
            dataBackendProvider.overrideWithValue(DataBackend.fake(FakeBackend())),
          ],
          child: MediaQuery(
            data: const MediaQueryData(size: _phone, disableAnimations: true),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: base.copyWith(textTheme: base.textTheme.apply(fontFamily: AppFonts.body)),
              locale: const Locale('ar'),
              supportedLocales: const [Locale('ar')],
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              home: const Directionality(textDirection: TextDirection.rtl, child: LoginScreen()),
            ),
          ),
        ),
      ),
    );
    await _settle(tester);
    await tester.tap(find.text('الدخول بالإيميل'));
    await _settle(tester);
    await tester.enterText(find.byType(TextField).first, 'owner@dardahab.com');
    await tester.enterText(find.byType(TextField).last, 'Secret123');
    FocusManager.instance.primaryFocus?.unfocus();
    final hidden = await grab(tester);
    await tester.tap(find.byKey(const ValueKey('loginPassEye')));
    final shown = await grab(tester);
    await saveSideBySide(tester, 'password_eye', [hidden, shown]);
  });

  // Inline «+ زبون جديد» from the sale form's customer picker.
  for (final (name, size) in [('desktop', _desktop), ('phone', _phone)]) {
    testWidgets('add customer inline $name', (tester) async {
      // The sales screen in a plain MaterialApp whose theme names the body
      // font explicitly (the test engine draws family-less text as boxes);
      // the app's own theme is unchanged.
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final base = buildTheme(shop.colors);
      await tester.pumpWidget(
        RepaintBoundary(
          key: shot,
          child: ProviderScope(
            overrides: [
              shopConfigProvider.overrideWithValue(shop),
              dataBackendProvider.overrideWithValue(DataBackend.fake(FakeBackend(signedInAs: Role.owner))),
            ],
            child: MediaQuery(
              data: MediaQueryData(size: size, disableAnimations: true),
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: base.copyWith(textTheme: base.textTheme.apply(fontFamily: AppFonts.body)),
                locale: const Locale('ar'),
                supportedLocales: const [Locale('ar')],
                localizationsDelegates: GlobalMaterialLocalizations.delegates,
                home: const Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: SalesScreen())),
              ),
            ),
          ),
        ),
      );
      await _settle(tester);
      await tester.ensureVisible(find.text('+ بيع جديد'));
      await tester.pump();
      await tester.tap(find.text('+ بيع جديد'));
      await _settle(tester);
      final picker = find.byKey(const ValueKey('customerPicker'));
      await tester.ensureVisible(picker);
      await tester.pump();
      await tester.tap(picker);
      final a = await grab(tester);
      await tester.tap(find.byKey(const ValueKey('customerAddNew')));
      await _settle(tester);
      await tester.enterText(find.byKey(const ValueKey('cuName')), 'أبو سامي');
      await tester.enterText(find.byKey(const ValueKey('cuPhone')), '0933 456 789');
      final b = await grab(tester);
      await saveSideBySide(tester, 'add_customer_inline_$name', [a, b]);
    });
  }

  // v1.3.4 «وضع الخصوصية». A screen in a plain MaterialApp whose theme names
  // the body font explicitly (the test engine draws family-less text as
  // boxes), with the app's NumberMaskScope above it; the app's own theme is
  // unchanged.
  Future<void> pumpScreen(WidgetTester tester, FakeBackend fake, Widget screen, {Size size = _phone}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final base = buildTheme(shop.colors);
    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: ProviderScope(
          overrides: [
            shopConfigProvider.overrideWithValue(shop),
            lockStoreProvider.overrideWithValue(InMemoryLockStore()),
            appVersionProvider.overrideWithValue('1.3.4'),
            updateCheckerProvider.overrideWithValue(UpdateChecker(fetch: (_) async => throw const SocketException('offline'))),
            dataBackendProvider.overrideWithValue(DataBackend.fake(fake)),
          ],
          child: MediaQuery(
            data: MediaQueryData(size: size, disableAnimations: true),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: base.copyWith(textTheme: base.textTheme.apply(fontFamily: AppFonts.body, fontFamilyFallback: const [AppFonts.symbols])),
              locale: const Locale('ar'),
              supportedLocales: const [Locale('ar')],
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: NumberMaskScope(child: child!)),
              home: Scaffold(body: screen),
            ),
          ),
        ),
      ),
    );
    await _settle(tester);
  }

  // The owner's «الدعم الفني» row: off (default) | on.
  testWidgets('privacy owner toggle', (tester) async {
    await pumpScreen(tester, FakeBackend(signedInAs: Role.owner), const SettingsScreen());
    await tester.tap(find.byKey(const ValueKey('groupHeader_team')));
    await _settle(tester);
    final off = await grab(tester);
    await tester.tap(find.byKey(const ValueKey('row_الدعم الفني')));
    final on = await grab(tester);
    await saveSideBySide(tester, 'privacy_owner_toggle', [off, on]);
  });

  // The developer account (holding an owner row) on the home / sales tab
  // while the owner keeps the numbers hidden.
  testWidgets('privacy masked home', (tester) async {
    final fake = FakeBackend()
      ..auth.publish(const AuthState(AuthStatus.signedIn, user: AppUser(id: 'u-dev', email: 'dev@dardahab.local', role: Role.owner, isDeveloper: true, memberId: 'm0')));
    // Tall phone: prices, summary and the day's sale cards in one image.
    await pumpScreen(tester, fake, const SalesScreen(), size: const Size(390, 2000));
    await save(tester, 'privacy_masked_home');
  });

  // v1.35: same developer view — the day's sale list is one «البيانات مخفية»
  // card (no items, no count).
  testWidgets('privacy lists hidden', (tester) async {
    final fake = FakeBackend()
      ..auth.publish(const AuthState(AuthStatus.signedIn, user: AppUser(id: 'u-dev', email: 'dev@dardahab.local', role: Role.owner, isDeveloper: true, memberId: 'm0')));
    await pumpScreen(tester, fake, const SalesScreen(), size: const Size(390, 1700));
    await save(tester, 'privacy_lists_hidden');
  });

  for (final (name, size) in [('desktop', _desktop), ('phone', _phone)]) {
    testWidgets('$name screens', (tester) async {
      await pumpApp(tester, size);
      await save(tester, '${name}_sales');

      await tester.ensureVisible(find.text('+ بيع جديد'));
      await tester.pump();
      await tester.tap(find.text('+ بيع جديد'));
      await _settle(tester);
      await save(tester, '${name}_sale_form');
      final cancel = find.text('إلغاء').last;
      await tester.ensureVisible(cancel);
      await tester.pump();
      await tester.tap(cancel);
      await _settle(tester);

      await goTab(tester, 'التقارير');
      await save(tester, '${name}_reports');

      await goTab(tester, 'الإعدادات');
      await tester.tap(find.byKey(const ValueKey('groupHeader_tools')));
      await _settle(tester);
      await save(tester, '${name}_settings');
    });
  }

  // 2026-12-09 (REFERENCE §21): «مساحة السيرفر» at 92 % (strip + page) and 6 %.
  testWidgets('storage page', (tester) async {
    Future<void> shotPage(FakeBackend fake, String name, {double scroll = 0}) async {
      tester.view.physicalSize = _phone;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final theme = buildTheme(shop.colors);
      await tester.pumpWidget(
        RepaintBoundary(
          key: shot,
          child: ProviderScope(
            key: UniqueKey(),
            overrides: [
              shopConfigProvider.overrideWithValue(shop),
              dataBackendProvider.overrideWithValue(DataBackend.fake(fake)),
            ],
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: AppFonts.body)),
              locale: const Locale('ar'),
              supportedLocales: const [Locale('ar')],
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: StorageBanner(child: w!)),
              home: const MediaQuery(data: MediaQueryData(size: _phone, disableAnimations: true), child: StoragePage()),
            ),
          ),
        ),
      );
      await _settle(tester);
      if (scroll != 0) {
        await tester.drag(find.byType(Scrollable).last, Offset(0, -scroll));
        await _settle(tester);
      }
      await save(tester, name);
    }

    await shotPage(FakeBackend(signedInAs: Role.owner)..storage.usedBytes = 460 * 1024 * 1024, 'storage_92_top');
    await shotPage(FakeBackend(signedInAs: Role.owner)..storage.usedBytes = 460 * 1024 * 1024, 'storage_92_bottom', scroll: 600);
    await shotPage(FakeBackend(signedInAs: Role.owner), 'storage_6_top');
  });

  // 2026-12-10: «راسل الدعم» row (owner) + the chat page after one message.
  testWidgets('support chat', (tester) async {
    await pumpScreen(tester, FakeBackend(signedInAs: Role.owner), const SettingsScreen());
    await tester.tap(find.byKey(const ValueKey('groupHeader_team')));
    await _settle(tester);
    final row = await grab(tester);
    final fake = FakeBackend(signedInAs: Role.owner);
    fake.supportSessions.accept();
    await fake.supportChat.send('مرحبا، سعر الأونصة ما عم يتحدث من الصبح');
    await pumpScreen(tester, fake, const SupportChatPage());
    final page = await grab(tester);
    await saveSideBySide(tester, 'support_chat', [row, page]);
  });

  // REFERENCE §21: «مساحة السيرفر» button inside لوحة المطوّر (phone).
  testWidgets('admin storage button', (tester) async {
    final fake = FakeBackend()..auth.signInAsDeveloper();
    tester.view.physicalSize = _phone;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final theme = buildTheme(shop.colors);
    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: ProviderScope(
          overrides: [
            shopConfigProvider.overrideWithValue(shop),
            lockStoreProvider.overrideWithValue(InMemoryLockStore()),
            dataBackendProvider.overrideWithValue(DataBackend.fake(fake)),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: AppFonts.body)),
            locale: const Locale('ar'),
            builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: w!),
            home: const AdminScreen(),
          ),
        ),
      ),
    );
    await _settle(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('adminStorage')));
    await _settle(tester);
    await save(tester, 'admin_storage');
  });

  // v151 «حسابات غير مؤكدة» in the owner's الموظفين page: the card | the confirm sheet.
  testWidgets('staff confirm', (tester) async {
    final fake = FakeBackend(signedInAs: Role.owner);
    fake.admin.unconfirmed.addAll([
      UnconfirmedUser(id: 'u-new', email: 'khaled.h@gmail.com', createdAt: DateTime.utc(2026, 12, 16)),
      UnconfirmedUser(id: 'u-added', email: 'rami.sales@gmail.com', createdAt: DateTime.utc(2026, 12, 15)),
    ]);
    final id = 'm-rami';
    fake.membersT[id] = Member(id: id, email: 'rami.sales@gmail.com', role: Role.sales, createdAt: DateTime.utc(2026, 12, 15));
    await fake.features.apply({'open': [Features.staffConfirm], 'known': [Features.staffConfirm], 'server_time': '2026-12-17T09:00:00Z'}, now: DateTime.utc(2026, 12, 17, 9));
    await pumpScreen(tester, fake, const EmployeesPage());
    await tester.ensureVisible(find.byKey(const ValueKey('unconfirmedStaff')));
    await _settle(tester);
    final card = await grab(tester);
    await tester.tap(find.byKey(const ValueKey('ucOk_u-new')));
    await _settle(tester);
    final sheet = await grab(tester);
    await saveSideBySide(tester, 'staff_confirm', [card, sheet]);
  });
}

/// Lets images decode (real async) and animations finish.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pump(const Duration(milliseconds: 500));
  }
}

class _NoBiometric implements BiometricAuth {
  @override
  Future<Set<BiometricKind>> available() async => {};
  @override
  Future<bool> authenticate(String reasonAr) async => false;
}

class _ShiftClock implements AppClock {
  _ShiftClock(this.base);
  final DateTime base;
  Duration shift = Duration.zero;
  @override
  DateTime now() => base.add(shift);
}

/// Stops at [fraction] of the manifest size (a download in progress).
class _HeldDownloader implements UpdateDownloader {
  _HeldDownloader(this.fraction);
  final double fraction;
  @override
  Future<File> download(Uri url, File dest, {int? expectedSize, DownloadProgress? onProgress}) {
    onProgress?.call(((expectedSize ?? 0) * fraction).round(), expectedSize);
    return Completer<File>().future;
  }
}

/// No platform side effects in screenshots.
class _ShotOps implements UpdatePlatformOps {
  @override
  Future<Directory> downloadDir() async => Directory.systemTemp;
  @override
  Future<void> runWindowsInstaller(File installer) async {}
  @override
  Future<void> exitApp() async {}
  @override
  Future<bool> canInstallPackages() async => true;
  @override
  Future<void> openInstallPermissionSettings() async {}
  @override
  Future<bool> openApk(File apk) async => true;
  @override
  Future<bool> openUrl(String url) async => true;
}
