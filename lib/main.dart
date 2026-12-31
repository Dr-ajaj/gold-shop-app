import 'data/backup/backup_vault.dart';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/app.dart';
import 'core/config/env.dart';
import 'core/config/shop_config.dart';
import 'core/providers.dart';
import 'data/fake/fake_backend.dart';
import 'data/showcase.dart';
import 'data/providers.dart';
import 'data/supabase/supabase_backend.dart';
import 'features/export/home_export_slot.dart';
import 'features/sales/widgets/sales_view.dart' show homeExportSlotProvider;
import 'data/sync/app_look.dart';
import 'data/sync/device_store.dart';
import 'features/diamond/show_app.dart';
import 'features/settings/settings_providers.dart' show appBuildProvider, appVersionProvider;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final shop = await ShopConfig.load();
  final info = await PackageInfo.fromPlatform();
  final build = resolveAppBuild(info.buildNumber);
  final overrides = [appVersionProvider.overrideWithValue(info.version), appBuildProvider.overrideWithValue(build), shopConfigProvider.overrideWithValue(shop), homeExportSlotProvider.overrideWithValue(homeExportSlotBuilder)];
  if (Env.demo) {
    // Explicit `--dart-define=DEMO=true` (tests / development only).
    overrides.add(dataBackendProvider.overrideWithValue(DataBackend.fake(FakeBackend(openTools: Env.toolsPreview))));
  } else if (shop.hasBackend && kIsWeb && showTokenOf(Uri.base) != null) {
    // A link of the shop's screen or of a private album: no account, no app.
    final db = SupabaseClient(shop.supabaseUrl, shop.supabaseAnonKey);
    return runApp(ShowApp(shop: shop, token: showTokenOf(Uri.base)!, source: ShowSource.server(db)));
  } else if (shop.hasBackend) {
    // Session is persisted by supabase_flutter (stays signed in).
    await Supabase.initialize(
      url: shop.supabaseUrl,
      publishableKey: shop.supabaseAnonKey,
      // implicit: email links (reset / confirm) open in a browser that has no PKCE verifier
      authOptions: const FlutterAuthClientOptions(authFlowType: AuthFlowType.implicit),
    );
    final store = await openDeviceStore(shop.shopId);
    await AppLookChoice.load(store);
    BackupVault? vault;
    try {
      vault = await openDeviceVault(shop.shopId);
    } catch (e) {
      debugPrint('no device backup: $e');
    }
    final backend = await SupabaseBackend.open(backupVault: vault, client: Supabase.instance.client, store: store, appVersion: info.version, appBuild: build, hubUrl: shop.hubUrl, hubKey: shop.hubKey, hubShopId: shop.shopId);
    overrides.add(dataBackendProvider.overrideWithValue(backend.data));
    if (backend.local.settingsV.autoRefresh) backend.prices.refresh();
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
  Widget build(BuildContext context) => const MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'إعدادات الاتصال بالخادم ناقصة.\nلا يعمل التطبيق دونها — تواصل مع الدعم.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, height: 1.8),
            ),
          ),
        ),
      ),
    ),
  );
}
