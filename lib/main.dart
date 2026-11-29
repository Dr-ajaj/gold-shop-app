import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/app.dart';
import 'core/config/shop_config.dart';
import 'core/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final shop = await ShopConfig.load();
  if (shop.hasBackend) {
    await Supabase.initialize(url: shop.supabaseUrl, publishableKey: shop.supabaseAnonKey);
  }
  runApp(ProviderScope(overrides: [shopConfigProvider.overrideWithValue(shop)], child: const GoldShopApp()));
}
