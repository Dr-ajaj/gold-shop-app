import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config/env.dart';
import 'contracts.dart';
import 'fake/fake_backend.dart';
import 'prices/live_prices_service.dart';
import 'providers.dart';

/// «حساب العرض» (REFERENCE §37): a reserved e-mail + password on the login
/// screen that opens the in-memory sample shop instead of the server.
///
/// Nothing is sent to the shop's server (no account, no member row), so the
/// owner never sees it and the real data is never read or written. Everything
/// typed during a showcase is forgotten when it signs out or the app closes.
abstract final class Showcase {
  static const email = showcaseEmail;

  /// Not a secret: it only opens sample data.
  static const password = 'Demo@2026';

  /// Seed data is written around this day; it is moved to the real today.
  static final _seedDay = DateTime.utc(2026, 11, 5);

  /// The showcase backend while one is open; null = the real app.
  static final active = ValueNotifier<DataBackend?>(null);

  static StreamSubscription<AuthState>? _sub;

  /// The app is a trial copy ([Env.trial]): it has nothing but the sample
  /// shop, with the real gold price.
  static bool trial = Env.trial;
  static Fetch? _fetch;

  static bool matches(String email, String password) =>
      email.trim().toLowerCase() == Showcase.email && password == Showcase.password;

  /// Opens the sample shop, signed in as its owner.
  static void start({DateTime? now, Fetch? fetch}) {
    // Before the seed: its texts use the Saudi words. Its currency is the
    // riyal, so the Saudi market (DisplayCurrencyScope follows a new choice).
    Terms.saudi = true;
    AppMarket.current = Market.saudi;
    final n = now ?? DateTime.now();
    final shift = DateTime.utc(n.year, n.month, n.day).difference(_seedDay).inDays;
    final f = FakeBackend(clock: const SystemClock(), shiftDays: shift, showcase: true, openTools: true, signedInAs: Role.owner);
    _sub?.cancel();
    _sub = f.auth.watch().listen((s) {
      if (s.status == AuthStatus.signedOut) stop();
    });
    if (trial) {
      _fetch = fetch;
      f.snapshotsT.clear();
      final prices = LivePricesService(settings: f.settings, snapshots: f.priceSnapshots, clock: f.clock, saudiNow: () => AppMarket.saudi, fetch: fetch);
      active.value = DataBackend.fake(f, prices: prices);
      unawaited(prices.refresh());
      return;
    }
    active.value = DataBackend.fake(f);
  }

  /// Back to the real app (its login screen).
  static void stop() {
    _sub?.cancel();
    _sub = null;
    if (trial) return start(fetch: _fetch); // signing out starts it afresh
    Terms.saudi = HomeShop.saudiByDefault;
    AppMarket.current = HomeShop.saudiByDefault ? Market.saudi : Market.syria;
    active.value = null;
  }
}

/// True while «حساب العرض» (the Saudi sample) is open.
final isShowcaseProvider = Provider<bool>((ref) => ref.watch(authServiceProvider).current.user?.email == Showcase.email);

/// [isShowcaseProvider] for plain helpers that only have a [BuildContext]
/// (dialogs and sheets). False without a [ProviderScope] above (widget tests).
bool isShowcase(BuildContext context) =>
    context.findAncestorWidgetOfExactType<UncontrolledProviderScope>() != null &&
    ProviderScope.containerOf(context, listen: false).read(isShowcaseProvider);

/// The Saudi app: a shop made for Saudi Arabia ([HomeShop.saudi]), or «حساب
/// العرض». Riyals, Saudi payment methods, no Syrian lira lines.
final saudiModeProvider = Provider<bool>((ref) => HomeShop.saudi || ref.watch(isShowcaseProvider));

/// [saudiModeProvider] for plain helpers that only have a [BuildContext].
bool isSaudiMode(BuildContext context) => HomeShop.saudi || isShowcase(context);
