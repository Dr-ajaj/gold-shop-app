/// Before / after pictures of the fixes of 2026-12-26 (Saudi app).
/// Skipped in the normal run; generate with:
///
///   flutter test --run-skipped --tags screenshots test/screenshots/saudi_shop_preview_test.dart
///
/// `PREVIEW_SHOP=<id>` shows another shop, after `dart tool/shop_identity.dart <id>`.
@Tags(['screenshots'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/prices/live_prices_service.dart';
import 'package:gold_shop_app/features/chat/chat_pages.dart';
import 'package:gold_shop_app/features/pieces/piece_form.dart' show piecePhotoPickerProvider;
import 'package:gold_shop_app/features/support_chat/support_chat_page.dart';
// ignore: depend_on_referenced_packages
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:gold_shop_app/features/sales/sales_screen.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:gold_shop_app/features/settings/settings_screen.dart';
import 'package:material_ui/material_ui.dart';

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

class _OnePicture extends ImagePickerPlatform {
  _OnePicture(this.bytes);
  final Uint8List bytes;
  @override
  Future<XFile?> getImageFromSource({required ImageSource source, ImagePickerOptions options = const ImagePickerOptions()}) async => XFile.fromData(bytes);
}

void main() {
  final out = Platform.environment['PREVIEW_DIR'] ?? '/home/claude/previews';
  final id = Platform.environment['PREVIEW_SHOP'] ?? 'saudi_base';
  final shop = ShopConfig.fromJson(id, {
    ...(jsonDecode(File('saudi/$id/shop.json').readAsStringSync()) as Map).cast<String, Object?>(),
    'name_ar': 'العميل رقم 1',
  }, dir: 'saudi/$id');
  const shot = ValueKey('screenshotRoot');

  setUpAll(() async {
    Directory(out).createSync(recursive: true);
    await _loadFonts();
  });

  Future<void> save(WidgetTester t, String name) async {
    // Photos are decoded outside the fake clock.
    await t.runAsync(() async {
      for (final e in find.byType(Image).evaluate().toList()) {
        await precacheImage((e.widget as Image).image, e);
      }
    });
    await _settle(t);
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(shot));
    await t.runAsync(() async {
      final ui.Image image = await boundary.toImage(pixelRatio: 1);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      image.dispose();
    });
  }

  Future<void> pump(WidgetTester t, Widget home, Size size, {bool chat = false}) async {
    HomeShop.saudi = Terms.saudi = true;
    addTearDown(() => HomeShop.saudi = Terms.saudi = false);
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final photo = File('assets/sample_pieces/bangle.jpg').readAsBytesSync();
    ImagePickerPlatform.instance = _OnePicture(photo);
    final b = chat ? (FakeBackend(signedInAs: Role.owner, showcase: true)..chat!.replyAfter = null..supportSessions.accept()) : FakeBackend(signedInAs: Role.owner, seed: false);
    if (!chat) {
      b.features.openForDemo({Features.workshop, Features.customOrders, Features.repairs, Features.priceAlerts, Features.saleDrafts});
      await b.settings.save(b.settings.current.withDisplayCurrency(DisplayCurrency.jod));
      final gold = const WorldGoldParser().parse('{"spot_usd_oz": 4350}') as GoldOk; // sample price
      b.snapshotsT.add(PriceSnapshot(id: 'g', takenAt: b.clock.now(), source: PriceSourceKind.world, gold: gold.byKarat));
    }
    final theme = buildTheme(shop.colors);
    await t.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: ProviderScope(
          overrides: [
            shopConfigProvider.overrideWithValue(shop),
            dataBackendProvider.overrideWithValue(DataBackend.fake(b)),
            if (!chat) pricesServiceProvider.overrideWithValue(LivePricesService(settings: b.settings, snapshots: b.priceSnapshots, clock: b.clock, saudi: true, fetch: (_) async => '')),
            lockStoreProvider.overrideWithValue(InMemoryLockStore()),
            piecePhotoPickerProvider.overrideWithValue(({required camera}) async => photo),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: AppFonts.body)),
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: DisplayCurrencyScope(child: child!)),
            home: home,
          ),
        ),
      ),
    );
    await _settle(t);
  }

  testWidgets('home prices', (t) async {
    await pump(t, const Scaffold(body: SalesScreen()), const Size(390, 760));
    await save(t, 'home');
  });
  testWidgets('settings', (t) async {
    await pump(t, const Scaffold(body: SettingsScreen()), const Size(390, 760));
    await t.tap(find.byKey(const ValueKey('groupHeader_team')));
    await save(t, 'settings');
  });
  testWidgets('support chat', (t) async {
    await pump(t, const SupportChatPage(), const Size(390, 700), chat: true);
    await t.tap(find.byKey(const ValueKey('supPhoto')));
    await _settle(t);
    await t.enterText(find.byKey(const ValueKey('supText')), 'شوفوا هالقطعة');
    await save(t, 'support');
  });
  testWidgets('staff chat', (t) async {
    await pump(t, const ChatPage('m1'), const Size(390, 700), chat: true);
    await t.tap(find.byTooltip('صورة'));
    await t.pumpAndSettle();
    await t.tap(find.text('المعرض'));
    await t.pumpAndSettle();
    if (find.byKey(const ValueKey('chatPending')).evaluate().isNotEmpty) await t.enterText(find.byKey(const ValueKey('chatText')), 'هذه القطعة للتصليح');
    await save(t, 'staff');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  });
}
