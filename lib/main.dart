import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/app.dart';
import 'core/config/env.dart';
import 'core/config/shop_config.dart';
import 'core/providers.dart';
import 'data/crash_report/crash_handlers.dart';
import 'data/crash_report/crash_report.dart';
import 'data/crash_report/hub_crash_sink.dart';
import 'data/fake/fake_backend.dart';
import 'data/providers.dart';
import 'data/supabase/supabase_backend.dart';
import 'features/export/home_export_slot.dart';
import 'features/sales/widgets/sales_view.dart' show homeExportSlotProvider;
import 'data/sync/sync_queue.dart';
import 'features/settings/settings_providers.dart' show appBuildProvider, appVersionProvider;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final shop = await ShopConfig.load();
  final info = await PackageInfo.fromPlatform();
  final build = resolveAppBuild(info.buildNumber);
  final overrides = [appVersionProvider.overrideWithValue(info.version), appBuildProvider.overrideWithValue(build), shopConfigProvider.overrideWithValue(shop), homeExportSlotProvider.overrideWithValue(homeExportSlotBuilder)];
  if (Env.demo) {
    // Explicit `--dart-define=DEMO=true` (tests / development only).
    overrides.add(dataBackendProvider.overrideWithValue(DataBackend.fake(FakeBackend())));
    // «تقارير الأعطال» stage 1 (§24): collected on the device, fake sink (no hub yet).
    installCrashHandlers(CrashReporter(store: MemoryStore(), sink: FakeCrashSink(), shopId: shop.shopId, appVersion: info.version, appBuild: build, platform: crashPlatformName()));
  } else if (shop.hasBackend) {
    // Session is persisted by supabase_flutter (stays signed in).
    await Supabase.initialize(
      url: shop.supabaseUrl,
      publishableKey: shop.supabaseAnonKey,
      // implicit: email links (reset / confirm) open in a browser that has no PKCE verifier
      authOptions: const FlutterAuthClientOptions(authFlowType: AuthFlowType.implicit),
    );
    // Web (PWA): online only, nothing is kept on the device between visits.
    final KeyValueStore store = kIsWeb ? MemoryStore() : FileStore(Directory('${(await getApplicationSupportDirectory()).path}/${shop.shopId}'));
    final backend = await SupabaseBackend.open(client: Supabase.instance.client, store: store, appVersion: info.version, appBuild: build, hubUrl: shop.hubUrl, hubKey: shop.hubKey, hubShopId: shop.shopId);
    overrides.add(dataBackendProvider.overrideWithValue(backend.data));
    // «تقارير الأعطال» (§24): only when this shop is linked to the hub.
    final hub = backend.hub;
    if (hub != null) {
      final crashes = CrashReporter(store: store, sink: HubCrashSink(hub), shopId: backend.hubShopId, appVersion: info.version, appBuild: build, platform: crashPlatformName());
      installCrashHandlers(crashes);
      unawaited(crashes.flush());
      Timer.periodic(const Duration(minutes: 5), (_) => crashes.flush());
    }
    if (backend.local.settingsV.autoRefresh) backend.prices.refresh();
  } else {
    // Never fall back to the demo backend in a real build.
    runApp(const ConfigErrorApp());
    return;
  }
  runApp(ProviderScope(overrides: overrides, child: const GoldShopApp()));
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
              'إعدادات الاتصال بالسيرفر ناقصة.\nالتطبيق ما بيشتغل بدونها — تواصل مع الدعم.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, height: 1.8),
            ),
          ),
        ),
      ),
    ),
  );
}
