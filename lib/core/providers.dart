import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:gold_shop_app/core/config/shop_config.dart';

/// The selected shop; overridden in `main()` after shop.json is loaded.
final shopConfigProvider = Provider<ShopConfig>(
  (ref) => throw UnimplementedError('shopConfigProvider must be overridden in main()'),
);
