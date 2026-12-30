import 'package:gold_shop_app/core/layout/direction.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/app/back_steps.dart';
import 'package:gold_shop_app/app/router.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_text_scale.dart';
import 'package:gold_shop_app/core/theme/seasonal/seasonal_providers.dart';
import 'package:gold_shop_app/core/theme/seasonal/seasonal_theme.dart';
import 'package:gold_shop_app/core/theme/seasonal/liberation_ribbon.dart';
import 'package:gold_shop_app/core/theme/seasonal/snow_overlay.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart' show buildTheme;
import 'package:gold_shop_app/core/theme/theme_reveal.dart';
import 'package:gold_shop_app/features/install/install_hint.dart';
import 'package:gold_shop_app/data/sync/app_theme_choice.dart' show darkThemeProvider;
import 'package:gold_shop_app/core/widgets/number_mask.dart';
import 'package:gold_shop_app/data/contracts.dart' show HomeShop, Terms;
import 'package:gold_shop_app/data/providers.dart';
import 'package:gold_shop_app/data/sync/app_language.dart' show englishProvider;
import 'package:gold_shop_app/features/admin/license_gate.dart';
import 'package:gold_shop_app/features/settings/widgets/force_update_gate.dart';
import 'package:gold_shop_app/features/settings/widgets/lock_gate.dart';
import 'package:gold_shop_app/features/settings/widgets/write_lock_banner.dart';
import 'package:gold_shop_app/features/storage/storage_banner.dart';
import 'package:gold_shop_app/features/support_consent/support_gate.dart';
import 'package:gold_shop_app/shops/registry.dart';

class GoldShopApp extends ConsumerStatefulWidget {
  const GoldShopApp({super.key, this.router});

  /// Injected in tests; built from [buildRouter] otherwise.
  final GoRouter? router;

  @override
  ConsumerState<GoldShopApp> createState() => _GoldShopAppState();
}

class _GoldShopAppState extends ConsumerState<GoldShopApp> with WidgetsBindingObserver {
  final _steps = HomeShop.saudi ? BackSteps(tabs: 5) : null;
  late final GoRouter _router = widget.router ?? buildRouter(auth: ref.read(authServiceProvider), screens: shopScreens(), steps: _steps);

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
    if (widget.router == null) _steps?.attach(_router);
    _recheck = Timer.periodic(seasonalRefreshEvery, (_) {
      if (mounted) unawaited(ref.read(licenseServiceProvider).refresh());
    });
  }

  @override
  void dispose() {
    _midnight?.cancel();
    _recheck?.cancel();
    _steps?.detach();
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

  /// The texts are read while widgets build, so a new language builds every
  /// open page again (pages, typed text and scroll stay as they are).
  void _speak({required bool english}) {
    if (Terms.englishChosen == english) return;
    Terms.englishChosen = english;
    void again(Element e) {
      e.markNeedsBuild();
      e.visitChildren(again);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) (context as Element).visitChildren(again);
    });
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
    // «الثيم» of this phone (the Saudi base app): the shop's night palette.
    final dark = ref.watch(darkThemeProvider);
    _speak(english: ref.watch(englishProvider));
    return MaterialApp.router(
      title: shop.nameAr,
      debugShowCheckedModeBanner: false,
      // The developer's seasonal theme (if on and the «ثلج» switch is on)
      // recolours every screen; without one this is the shop theme as is.
      theme: dark ? _night(buildTheme(shop.darkColors), seasonal) : buildShopTheme(shop.colors, seasonal: seasonal),
      // The circle of «الثيم» is the animation of its own change.
      themeAnimationDuration: ThemeReveal.switching ? Duration.zero : seasonalTransition,
      themeMode: ThemeMode.light,
      locale: Locale(Terms.english ? 'en' : 'ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: _router,
      // Arabic UI is always right-to-left; a newer published version blocks
      // the app (ForceUpdateGate) before anything else. WriteLockBanner shows
      // while the local write lock refuses data entry (offline / outdated).
      // Snow falls over everything while the winter theme shows (no taps).
      builder: (context, child) => Directionality(
        textDirection: appDirection,
        // The Saudi base's text a step smaller (Dar Dahab: unchanged).
        child: AppTextScale(child: ThemeReveal(child: InstallHint(child: SnowOverlay(
          enabled: seasonal == SeasonalTheme.winter,
          light: HomeShop.saudi,
          // «وضع الخصوصية»: ★★★ instead of business numbers for the
          // developer account until the owner allows tech support.
          child: NumberMaskScope(
            child: DisplayCurrencyScope(child: LiberationRibbon(
              child: ForceUpdateGate(child: AppLockGate(child: SupportGate(child: LicenseGate(child: WriteLockBanner(child: StorageBanner(child: child!)))))),
            )),
          ),
        )))),
      ),
    );
  }
}

/// The night theme keeps the seasonal decorations (snow caps) without the
/// seasonal day colours.
ThemeData _night(ThemeData t, SeasonalTheme? seasonal) => seasonal == null ? t : t.copyWith(extensions: [...t.extensions.values, SeasonalDecor(seasonal)]);
