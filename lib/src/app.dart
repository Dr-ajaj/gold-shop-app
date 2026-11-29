import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'providers.dart';
import 'router/app_router.dart';
import 'theme/app_theme.dart';

class GoldShopApp extends ConsumerStatefulWidget {
  const GoldShopApp({super.key, this.router});

  /// Injected in tests; built from [buildRouter] otherwise.
  final GoRouter? router;

  @override
  ConsumerState<GoldShopApp> createState() => _GoldShopAppState();
}

class _GoldShopAppState extends ConsumerState<GoldShopApp> {
  late final GoRouter _router = widget.router ?? buildRouter();

  @override
  Widget build(BuildContext context) {
    final shop = ref.watch(shopConfigProvider);
    return MaterialApp.router(
      title: shop.nameAr,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(shop.colors),
      themeMode: ThemeMode.light,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: _router,
      // Arabic UI is always right-to-left.
      builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
    );
  }
}
