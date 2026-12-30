import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/app/router.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/theme/seasonal/seasonal_providers.dart';
import 'package:gold_shop_app/core/theme/seasonal/seasonal_theme.dart';
import 'package:gold_shop_app/core/theme/seasonal/liberation_ribbon.dart';
import 'package:gold_shop_app/core/theme/seasonal/snow_overlay.dart';
import 'package:gold_shop_app/core/widgets/number_mask.dart';
import 'package:gold_shop_app/data/providers.dart';
import 'package:gold_shop_app/data/sync/app_look.dart';
import 'package:gold_shop_app/features/admin/license_gate.dart';
import 'package:gold_shop_app/features/settings/widgets/force_update_gate.dart';
import 'package:gold_shop_app/features/settings/widgets/lock_gate.dart';
import 'package:gold_shop_app/features/settings/widgets/look_button.dart' show lookStepDuration;
import 'package:gold_shop_app/features/settings/widgets/write_lock_banner.dart';
import 'package:gold_shop_app/features/storage/storage_banner.dart';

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

  /// Asks the server again every few minutes while open (license, block and
  /// the developer's seasonal theme reach the shop without an update; resume
  /// re-checks through [LicenseGate]).
  Timer? _recheck;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleMidnight();
    _recheck = Timer.periodic(seasonalRefreshEvery, (_) {
      if (mounted) unawaited(ref.read(licenseServiceProvider).refresh());
    });
  }

  @override
  void dispose() {
    _midnight?.cancel();
    _recheck?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// A change of «الشكل» blends as long as the button moves; a change of the
  /// seasonal theme keeps its own time.
  AppLook? _lastLook;
  Duration _themeTime = seasonalTransition;
  SeasonalTheme? _lastSeasonal;

  /// «مزامنة مع نظام الجهاز»: the device went light / dark.
  @override
  void didChangePlatformBrightness() {
    if (AppLookChoice.followSystem.value) ref.invalidate(appLookProvider);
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
    final seasonal = ref.watch(shownSeasonalThemeProvider);
    // «الشكل» of this phone: فاتح is the shop theme as is.
    final look = ref.watch(appLookProvider);
    final dark = look != AppLook.light;
    if (look != _lastLook) {
      _themeTime = _lastLook == null ? seasonalTransition : lookStepDuration;
      _lastLook = look;
      _lastSeasonal = seasonal;
    } else if (seasonal != _lastSeasonal) {
      _themeTime = seasonalTransition;
      _lastSeasonal = seasonal;
    }
    return MaterialApp.router(
      title: shop.nameAr,
      debugShowCheckedModeBanner: false,
      // The developer's seasonal theme (if on and the «ثلج» switch is on)
      // recolours every screen; without one this is the shop theme as is.
      theme: switch (look) {
        AppLook.light => buildShopTheme(shop.colors, seasonal: seasonal),
        AppLook.dusk => _darkTheme(ShopColors.dusk, seasonal),
        AppLook.night => _darkTheme(ShopColors.night, seasonal),
      },
      themeAnimationDuration: _themeTime,
      themeAnimationCurve: Curves.easeInOutCubic,
      themeMode: ThemeMode.light,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: _router,
      // Arabic UI is always right-to-left; a newer published version blocks
      // the app (ForceUpdateGate) before anything else. WriteLockBanner shows
      // while the local write lock refuses data entry (offline / outdated).
      // Snow falls over everything while the winter theme shows (no taps).
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        // Status bar icons that read on the screen behind them.
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
            statusBarBrightness: dark ? Brightness.dark : Brightness.light,
          ),
          child: SnowOverlay(
          enabled: seasonal == SeasonalTheme.winter,
          // «وضع الخصوصية»: ★★★ instead of business numbers for the
          // developer account until the owner allows tech support.
          child: NumberMaskScope(
            child: DisplayCurrencyScope(child: LiberationRibbon(
              child: ForceUpdateGate(child: AppLockGate(child: LicenseGate(child: WriteLockBanner(child: StorageBanner(child: child!))))),
            )),
          ),
        ),
        ),
      ),
    );
  }
}

/// «غروب» / «ليلي»: the dark palette, keeping the seasonal decorations (snow
/// caps) without the seasonal day colours.
ThemeData _darkTheme(ShopColors c, SeasonalTheme? seasonal) {
  final t = buildTheme(c);
  return seasonal == null ? t : t.copyWith(extensions: [...t.extensions.values, SeasonalDecor(seasonal)]);
}
