import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/app/router.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/providers.dart';
import 'package:gold_shop_app/features/admin/license_gate.dart';
import 'package:gold_shop_app/features/settings/widgets/force_update_gate.dart';
import 'package:gold_shop_app/features/settings/widgets/lock_gate.dart';
import 'package:gold_shop_app/features/settings/widgets/write_lock_banner.dart';

class GoldShopApp extends ConsumerStatefulWidget {
  const GoldShopApp({super.key, this.router});

  /// Injected in tests; built from [buildRouter] otherwise.
  final GoRouter? router;

  @override
  ConsumerState<GoldShopApp> createState() => _GoldShopAppState();
}

class _GoldShopAppState extends ConsumerState<GoldShopApp> with WidgetsBindingObserver {
  late final GoRouter _router = widget.router ?? buildRouter(auth: ref.read(authServiceProvider));

  /// Fires just after local midnight to move [todayProvider] to the new day.
  Timer? _midnight;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleMidnight();
  }

  @override
  void dispose() {
    _midnight?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshToday();
  }

  void _refreshToday() {
    if (!mounted) return;
    ref.read(todayProvider.notifier).refresh();
    _scheduleMidnight();
  }

  void _scheduleMidnight() {
    _midnight?.cancel();
    final now = DateTime.now();
    final next = DateTime(now.year, now.month, now.day + 1);
    _midnight = Timer(next.difference(now) + const Duration(seconds: 1), _refreshToday);
  }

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
      // Arabic UI is always right-to-left; a newer published version blocks
      // the app (ForceUpdateGate) before anything else. WriteLockBanner shows
      // while the local write lock refuses data entry (offline / outdated).
      builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: ForceUpdateGate(child: AppLockGate(child: LicenseGate(child: WriteLockBanner(child: child!))))),
    );
  }
}
