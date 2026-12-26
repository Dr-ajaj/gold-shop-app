/// Seasonal themes the developer switches on remotely per shop
/// (`shops.active_theme`). Add a theme: a new [SeasonalTheme] value with its
/// server id, an entry in the server's allowed list (migration), a palette
/// and its decorations (overlay / caps) keyed by the id.
library;

import 'package:gold_core/gold_core.dart' show tr;
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';

enum SeasonalTheme {
  /// Christmas / winter: falling snow, icy-blue palette, snow caps.
  winter('winter', 'ثيم الكريسماس ❄', 'ثلج');

  const SeasonalTheme(this.id, this.nameAr, this._switchLabelAr);

  /// Server id (`shops.active_theme`).
  final String id;

  /// Name in the developer panel.
  final String nameAr;

  /// Label of the owner's on/off switch.
  final String _switchLabelAr;
  String get switchLabelAr => tr(_switchLabelAr);

  /// Unknown / empty ids (e.g. a theme newer than this build) → null.
  static SeasonalTheme? parse(String? id) {
    final s = id?.trim().toLowerCase();
    if (s == null || s.isEmpty) return null;
    for (final t in values) {
      if (t.id == s) return t;
    }
    return null;
  }

  /// Palette derived from the shop's own colours.
  ShopColors palette(ShopColors base) => switch (this) {
    winter => winterPalette(base),
  };
}

/// Icy-blue variant of the shop palette: primary buttons / accents move from
/// gold to #3F6E8C (white text on it), background / cards / borders to the
/// winter tones. Text, label, value, danger and ok colours stay the shop's.
ShopColors winterPalette(ShopColors base) => base.copyWith(
  bg: const Color(0xFFEEF3F7),
  card: const Color(0xFFFBFDFF),
  line: const Color(0xFFCFDCE6),
  primary: const Color(0xFF3F6E8C),
  primaryPress: const Color(0xFF335C76),
  soft: const Color(0xFFE2EBF2),
  onPrimary: Colors.white,
);

/// Which seasonal theme the current [ThemeData] draws (decorations read it).
@immutable
class SeasonalDecor extends ThemeExtension<SeasonalDecor> {
  const SeasonalDecor(this.theme);
  final SeasonalTheme? theme;

  @override
  SeasonalDecor copyWith({SeasonalTheme? theme}) => SeasonalDecor(theme ?? this.theme);

  @override
  SeasonalDecor lerp(SeasonalDecor? other, double t) => t < .5 ? this : (other ?? this);
}

extension SeasonalDecorX on BuildContext {
  /// Seasonal theme drawn right now (null = the shop's normal look).
  SeasonalTheme? get seasonal => Theme.of(this).extension<SeasonalDecor>()?.theme;
}

/// The shop theme, or its [seasonal] variant (same [buildTheme], so every
/// screen follows the palette).
ThemeData buildShopTheme(ShopColors c, {SeasonalTheme? seasonal}) {
  if (seasonal == null) return buildTheme(c);
  final t = buildTheme(seasonal.palette(c));
  return t.copyWith(extensions: [...t.extensions.values, SeasonalDecor(seasonal)]);
}

/// Duration of the switch between the normal and the seasonal look.
const seasonalTransition = Duration(milliseconds: 600);
