import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/app.dart';
import 'core/config/shop_config.dart';
import 'core/providers.dart';
import 'data/providers.dart';
import 'data/supabase/supabase_backend.dart';
import 'features/export/home_export_slot.dart';
import 'features/sales/widgets/sales_view.dart' show homeExportSlotProvider;
import 'data/sync/sync_queue.dart';
import 'features/settings/settings_providers.dart' show appVersionProvider;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final shop = await ShopConfig.load();
  final info = await PackageInfo.fromPlatform();
  final overrides = [appVersionProvider.overrideWithValue(info.version), shopConfigProvider.overrideWithValue(shop), homeExportSlotProvider.overrideWithValue(homeExportSlotBuilder)];
  if (shop.hasBackend) {
    // Session is persisted by supabase_flutter (stays signed in).
    await Supabase.initialize(url: shop.supabaseUrl, publishableKey: shop.supabaseAnonKey);
    final dir = Directory('${(await getApplicationSupportDirectory()).path}/${shop.shopId}');
    final backend = await SupabaseBackend.open(client: Supabase.instance.client, store: FileStore(dir));
    overrides.add(dataBackendProvider.overrideWithValue(backend.data));
    if (backend.local.settingsV.autoRefresh) backend.prices.refresh();
  }
  runApp(ProviderScope(overrides: overrides, child: const GoldShopApp()));
}
