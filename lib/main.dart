import 'package:gold_shop_app/core/layout/direction.dart';
import 'package:gold_core/gold_core.dart' show tr;
import 'data/backup/backup_vault.dart';
import 'data/sync/app_theme_choice.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/app.dart';
import 'app/remember_me.dart';
import 'app/back_history_stub.dart' if (dart.library.js_interop) 'app/back_history_web.dart';
import 'core/config/env.dart';
import 'core/config/shop_config.dart';
import 'core/providers.dart';
import 'data/contracts.dart' show AppMarket, DisplayCurrency, DisplayCurrencyX, HomeShop, Market, Terms;
import 'data/fake/fake_backend.dart';
import 'data/showcase.dart';
import 'data/providers.dart';
import 'data/supabase/supabase_backend.dart';
import 'features/diamond/show_app.dart';
import 'features/export/home_export_slot.dart';
import 'features/install/install_env.dart' show InstallEnv;
import 'features/sales/widgets/sales_view.dart' show homeExportSlotProvider;
import 'app/rail_prefs.dart' show RailPrefs;
import 'data/sync/app_language.dart' show AppLanguage;
import 'l10n/en.dart';
import 'data/sync/device_store.dart';
import 'features/settings/settings_providers.dart' show appBuildProvider, appVersionProvider;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Asked at once: on the web it is a request of its own (version.json), so it
  // now runs beside the shop's own instead of after it.
  final infoAsked = PackageInfo.fromPlatform();
  final shop = await ShopConfig.load();
  HomeShop.saudi = shop.saudiBase;
  HomeShop.country = shop.country;
  // The wording of the market a never-chosen currency opens in; the shown
  // currency moves it afterwards (DisplayCurrencyScope).
  Terms.saudi = HomeShop.saudiByDefault;
  AppMarket.current = HomeShop.saudiByDefault ? Market.saudi : Market.syria;
  Terms.dictionary = english;
  if (shop.saudiBase) ownBrowserHistory();
  // The browser's install offer, kept for «ثبّت التطبيق» (web only).
  if (shop.saudiBase) InstallEnv.listen();
  // A link of the shop's screen or of a private album: no account, no app.
  final shown = shop.saudiBase && shop.hasBackend ? showTokenOf(Uri.base) : null;
  if (shown != null) {
    infoAsked.ignore();
    final db = SupabaseClient(shop.supabaseUrl, shop.supabaseAnonKey);
    return runApp(ShowApp(shop: shop, token: shown, source: ShowSource.server(db)));
  }
  final info = await infoAsked;
  final build = resolveAppBuild(info.buildNumber);
  final overrides = [appVersionProvider.overrideWithValue(info.version), appBuildProvider.overrideWithValue(build), shop.saudiBase ? shopConfigProvider.overrideWith((ref) => shop.named(ref.watch(serverShopNameProvider))) : shopConfigProvider.overrideWithValue(shop), homeExportSlotProvider.overrideWithValue(homeExportSlotBuilder)];
  if (Env.trial) {
    if (shop.saudiBase) {
      final store = await openDeviceStore(shop.shopId);
      await AppLanguage.load(store);
      await RailPrefs.load(store);
      await AppThemeChoice.load(store);
    }
    Showcase.start();
  } else if (Env.demo) {
    // Explicit `--dart-define=DEMO=true` (tests / development only).
    overrides.add(dataBackendProvider.overrideWithValue(DataBackend.fake(FakeBackend(openTools: Env.toolsPreview))));
  } else if (shop.hasBackend) {
    // Session is persisted by supabase_flutter (stays signed in).
    await Supabase.initialize(
      url: shop.supabaseUrl,
      publishableKey: shop.supabaseAnonKey,
      // implicit: email links (reset / confirm) open in a browser that has no PKCE verifier
      // Two shops on one server and one site (dr-ajaj.github.io) would share
      // the browser's session; each Saudi-base shop keeps its own.
      authOptions: FlutterAuthClientOptions(
        authFlowType: AuthFlowType.implicit,
        localStorage: shop.saudiBase && kIsWeb ? SharedPreferencesLocalStorage(persistSessionKey: 'sb-${shop.shopId}-auth-token') : null,
      ),
    );
    final store = await openDeviceStore(shop.shopId);
    if (shop.saudiBase) {
      await RememberMe.load(store);
      if (!RememberMe.on.value && Supabase.instance.client.auth.currentSession != null) {
        await Supabase.instance.client.auth.signOut(scope: SignOutScope.local);
      }
      await AppLanguage.load(store);
      await RailPrefs.load(store);
      await AppThemeChoice.load(store);
    }
    BackupVault? vault;
    try {
      vault = await openDeviceVault(shop.shopId);
    } catch (e) {
      debugPrint('no device backup: $e');
    }
    final backend = await SupabaseBackend.open(backupVault: vault, client: Supabase.instance.client, store: store, appVersion: info.version, appBuild: build, hubUrl: shop.hubUrl, hubKey: shop.hubKey, hubShopId: shop.shopId, waitForSignIn: !shop.saudiBase);
    overrides.add(dataBackendProvider.overrideWithValue(backend.data));
    // The market of the currency the shop chose last (REFERENCE §74).
    final market = AppMarket.of(saudiApp: HomeShop.saudi, syrianPound: backend.local.settingsV.displayCurrency == DisplayCurrency.syp);
    if (market != AppMarket.current) {
      AppMarket.current = market;
      Terms.saudi = market == Market.saudi;
      backend.prices.marketChanged(); // its prices, fetched when allowed
    } else if (backend.local.settingsV.autoRefresh) {
      backend.prices.refresh();
    }
  } else {
    // Never fall back to the demo backend in a real build.
    runApp(const ConfigErrorApp());
    return;
  }
  runApp(ShowcaseHost(overrides: overrides));
}

/// The app, or the showcase sample shop while «حساب العرض» is open (a fresh
/// [ProviderScope] each time, so nothing of the real session leaks in).
class ShowcaseHost extends StatelessWidget {
  const ShowcaseHost({super.key, required this.overrides});
  final List<Override> overrides;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<DataBackend?>(
    valueListenable: Showcase.active,
    builder: (context, demo, _) => demo == null
        ? ProviderScope(key: const ValueKey('real'), overrides: overrides, child: const GoldShopApp())
        : ProviderScope(key: ObjectKey(demo), overrides: [...overrides, dataBackendProvider.overrideWithValue(demo)], child: const GoldShopApp()),
  );
}

/// Shown when Supabase is not configured (and DEMO is off).
class ConfigErrorApp extends StatelessWidget {
  const ConfigErrorApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Directionality(
      textDirection: appDirection,
      child: Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              tr('إعدادات الاتصال بالخادم ناقصة.\nلا يعمل التطبيق دونها — تواصل مع الدعم.'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, height: 1.8),
            ),
          ),
        ),
      ),
    ),
  );
}
