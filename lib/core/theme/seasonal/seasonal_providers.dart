import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:gold_shop_app/data/data.dart';

import 'seasonal_theme.dart';

/// Theme the developer switched on for this app's shop (null = none, or a
/// theme this build does not know). Decides whether the «ثلج» switch shows.
final activeSeasonalThemeProvider = Provider<SeasonalTheme?>(
  (ref) => SeasonalTheme.parse(ref.watch(seasonalThemeStateProvider.select((s) => s.value?.active))),
);

/// Theme drawn right now: the active one while the device's switch is on.
final shownSeasonalThemeProvider = Provider<SeasonalTheme?>((ref) {
  final on = ref.watch(seasonalThemeStateProvider.select((s) => s.value?.enabled ?? true));
  return on ? ref.watch(activeSeasonalThemeProvider) : null;
});

/// How often the app asks the server again while open (`access_status`).
const seasonalRefreshEvery = Duration(minutes: 5);
