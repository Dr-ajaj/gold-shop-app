import 'package:gold_core/gold_core.dart' show tr;
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'env.dart';

/// Colour tokens of a shop (same names as the prototype's `:root` CSS vars).
@immutable
class ShopColors {
  const ShopColors({
    required this.bg,
    required this.card,
    required this.line,
    required this.text,
    required this.label,
    required this.value,
    required this.primary,
    required this.primaryPress,
    required this.soft,
    required this.danger,
    required this.ok,
    Color? onPrimary,
    this.dark = false,
    // ignore: prefer_initializing_formals
  }) : _onPrimary = onPrimary;

  final Color bg, card, line, text, label, value, primary, primaryPress, soft, danger, ok;
  final Color? _onPrimary;

  /// The night palette («الثيم» داكن): light words on dark cards.
  final bool dark;

  /// Fill of the dark pills and boxes (`.kpill`, the karat pill, icon boxes):
  /// the dark brown [value] by day, the gold [primary] at night (cream words on
  /// cream would not read).
  Color get ink => dark ? primary : value;

  /// Words and icons on [ink].
  Color get onInk => dark ? onPrimary : const Color(0xFFF7F3ED);

  /// Text / icons on [primary] (the shop palette uses [text]; a seasonal
  /// palette with a dark primary sets white).
  Color get onPrimary => _onPrimary ?? text;

  ShopColors copyWith({Color? bg, Color? card, Color? line, Color? text, Color? label, Color? value, Color? primary, Color? primaryPress, Color? soft, Color? danger, Color? ok, Color? onPrimary, bool? dark}) => ShopColors(
    bg: bg ?? this.bg,
    card: card ?? this.card,
    line: line ?? this.line,
    text: text ?? this.text,
    label: label ?? this.label,
    value: value ?? this.value,
    primary: primary ?? this.primary,
    primaryPress: primaryPress ?? this.primaryPress,
    soft: soft ?? this.soft,
    danger: danger ?? this.danger,
    ok: ok ?? this.ok,
    onPrimary: onPrimary ?? _onPrimary,
    dark: dark ?? this.dark,
  );

  /// Colour-by-colour blend (theme switch animation).
  static ShopColors lerp(ShopColors a, ShopColors b, double t) {
    Color l(Color x, Color y) => Color.lerp(x, y, t)!;
    return ShopColors(
      bg: l(a.bg, b.bg),
      card: l(a.card, b.card),
      line: l(a.line, b.line),
      text: l(a.text, b.text),
      label: l(a.label, b.label),
      value: l(a.value, b.value),
      primary: l(a.primary, b.primary),
      primaryPress: l(a.primaryPress, b.primaryPress),
      soft: l(a.soft, b.soft),
      danger: l(a.danger, b.danger),
      ok: l(a.ok, b.ok),
      onPrimary: (a._onPrimary == null && b._onPrimary == null) ? null : l(a.onPrimary, b.onPrimary),
      dark: t < .5 ? a.dark : b.dark,
    );
  }

  static Color _hex(Object? v, String fallback) {
    final s = ((v as String?) ?? fallback).replaceFirst('#', '');
    return Color(int.parse(s.length == 6 ? 'FF$s' : s, radix: 16));
  }

  factory ShopColors.fromJson(Map<String, Object?> j, {bool dark = false}) => ShopColors(
    dark: dark,
    bg: _hex(j['bg'], '#F7F3ED'),
    card: _hex(j['card'], '#FCFAF7'),
    line: _hex(j['line'], '#D6CBBE'),
    text: _hex(j['text'], '#2B1F1A'),
    label: _hex(j['label'], '#6F5E54'),
    value: _hex(j['value'], '#4A332C'),
    primary: _hex(j['primary'], '#C9A44A'),
    primaryPress: _hex(j['primary_press'], '#B38F3C'),
    soft: _hex(j['soft'], '#EAE2D7'),
    danger: _hex(j['danger'], '#A23B2A'),
    ok: _hex(j['ok'], '#4D6B2A'),
    // Words on a dark main colour (shop.json `on_primary`); absent = [text].
    onPrimary: j['on_primary'] == null ? null : _hex(j['on_primary'], ''),
  );

  /// Ivory palette of customer #1 (fallback).
  static final ivory = ShopColors.fromJson(const {});

  /// The charcoal night palette (solid, no gradients): a shop without its own
  /// `dark_colors` in shop.json gets this one.
  static final charcoal = ShopColors.fromJson(charcoalJson, dark: true);
  static const charcoalJson = {
    'bg': '#1E1D1B',
    'card': '#282624',
    'line': '#3D3A36',
    'soft': '#33302D',
    'text': '#F3EEE6',
    'label': '#B8AFA3',
    'value': '#E9E2D6',
    'primary': '#D4AF5A',
    'primary_press': '#B8963F',
    'danger': '#E58A75',
    'ok': '#9DBF6E',
    'on_primary': '#1E1D1B',
  };
}

/// White-label config loaded from `shops/<SHOP>/shop.json`, or from
/// `saudi/<SHOP>/shop.json` for a Saudi shop.
@immutable
class ShopConfig {
  const ShopConfig({
    required this.shopId,
    required this.nameAr,
    required this.nameEn,
    required this.customerNo,
    required this.owner,
    required this.taglineAr,
    required this.colors,
    required this.logoAsset,
    required this.logoMaskAsset,
    required this.supabaseUrl,
    required this.supabaseAnonKey,
    this.googleEnabled = false,
    this.hubUrl = '',
    this.hubKey = '',
    this.screenThemes = const [],
    this.shamcashQrAsset,
    this.country = 'SY',
    this.base = '',
    String? appName,
    this.logoGold = true,
    this.logoStar = true,
    this.logoName = false,
    ShopColors? darkColors,
  }) : appName = appName ?? nameAr,
       // ignore: prefer_initializing_formals
       _darkColors = darkColors;

  /// The night palette of «الثيم» (shop.json `dark_colors`, else charcoal).
  ShopColors get darkColors => _darkColors ?? ShopColors.charcoal;
  final ShopColors? _darkColors;

  /// The app's name on the phone (shop.json `display_name`, else [nameAr]).
  final String appName;

  /// The big logo is painted in shimmering gold (shop.json `logo_gold`); false
  /// shows the logo in its own colours.
  final bool logoGold;

  /// A small star twinkles over the gold logo, placed for customer #1's shape
  /// (shop.json `logo_star`).
  final bool logoStar;

  /// The logo is an emblem alone and the shop's name is written under it (shop.json
  /// `logo_name`), so a new name from the hub shows there too.
  final bool logoName;

  /// Country of the shop (shop.json `country`): `SY` (default) or `SA`.
  final String country;
  bool get isSaudi => country == 'SA';

  /// The app it is built on (shop.json `base`): `saudi` for a Syrian shop on
  /// the Saudi base app (REFERENCE §74), '' = its country's own app.
  final String base;

  /// The Saudi base app: a Saudi shop, or a Syrian one built on it. Its
  /// market then follows the chosen currency (`HomeShop`, `Market`).
  bool get saudiBase => isSaudi || base == 'saudi';

  /// The shop's Sham Cash receive-code image (shop.json `shamcash_qr`), shown
  /// when «شام كاش» is picked as a payment method. Null = not shown.
  final String? shamcashQrAsset;

  /// Themes of the shop's TV price screen (shop.json `screen_themes`, id +
  /// Arabic name). Empty = the shop has no screen, so no picker is shown.
  final List<(String, String)> screenThemes;

  final String shopId, nameAr, nameEn, owner, taglineAr;
  final int customerNo;
  final ShopColors colors;

  /// Asset paths, e.g. `shops/dar_dahab/logo.png` or `saudi/<id>/logo.png`.
  final String logoAsset, logoMaskAsset;
  final String supabaseUrl;

  /// `--dart-define=SUPABASE_ANON_KEY` if given, else `supabase_anon_key` of shop.json.
  final String supabaseAnonKey;

  /// Show the Google sign-in button (provider must be enabled on Supabase).
  final bool googleEnabled;

  bool get hasBackend => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

  /// Developer's hub «قاعدة البيانات» (`hub_url` / `hub_key`, publishable key).
  /// When set, the app asks it (`shop_gate`) whether the developer still has
  /// access to this shop's Supabase; if not, data entry stops (read-only).
  final String hubUrl, hubKey;
  bool get hasHub => hubUrl.isNotEmpty && hubKey.isNotEmpty;

  /// The same shop under the name its server gives it ('' = keep).
  ShopConfig named(String name) => name.isEmpty || name == nameAr
      ? this
      : ShopConfig(
          shopId: shopId,
          nameAr: name,
          nameEn: nameEn,
          customerNo: customerNo,
          owner: owner,
          taglineAr: taglineAr,
          colors: colors,
          logoAsset: logoAsset,
          logoMaskAsset: logoMaskAsset,
          supabaseUrl: supabaseUrl,
          supabaseAnonKey: supabaseAnonKey,
          googleEnabled: googleEnabled,
          hubUrl: hubUrl,
          hubKey: hubKey,
          screenThemes: screenThemes,
          shamcashQrAsset: shamcashQrAsset,
          country: country,
          base: base,
          appName: appName,
          logoGold: logoGold,
          logoStar: logoStar,
          logoName: logoName,
          darkColors: _darkColors,
        );

  factory ShopConfig.fromJson(String shopId, Map<String, Object?> j, {String? dir}) {
    dir ??= 'shops/$shopId';
    return ShopConfig(
      shopId: shopId,
      nameAr: j['name_ar'] as String,
      nameEn: (j['name_en'] as String?) ?? shopId,
      customerNo: (j['customer_no'] as num?)?.toInt() ?? 0,
      owner: (j['owner'] as String?) ?? '',
      taglineAr: (j['tagline_ar'] as String?) ?? tr('حسابات المبيعات والمشتريات'),
      colors: ShopColors.fromJson((j['colors'] as Map?)?.cast<String, Object?>() ?? const {}),
      darkColors: j['dark_colors'] is Map ? ShopColors.fromJson({...ShopColors.charcoalJson, ...(j['dark_colors'] as Map).cast<String, Object?>()}, dark: true) : null,
      logoAsset: '$dir/${(j['logo'] as String?) ?? 'logo.png'}',
      logoMaskAsset: '$dir/${(j['logo_mask'] as String?) ?? 'logo_mask.png'}',
      supabaseUrl: Env.supabaseUrl.isNotEmpty ? Env.supabaseUrl : (j['supabase_url'] as String?) ?? '',
      supabaseAnonKey: Env.supabaseAnonKey.isNotEmpty ? Env.supabaseAnonKey : (j['supabase_anon_key'] as String?) ?? '',
      googleEnabled: (j['google_enabled'] as bool?) ?? false,
      hubUrl: (j['hub_url'] as String?) ?? '',
      hubKey: (j['hub_key'] as String?) ?? '',
      appName: j['display_name'] as String?,
      logoGold: (j['logo_gold'] as bool?) ?? true,
      logoStar: (j['logo_star'] as bool?) ?? true,
      logoName: (j['logo_name'] as bool?) ?? false,
      country: ((j['country'] as String?) ?? 'SY').toUpperCase(),
      base: ((j['base'] as String?) ?? '').toLowerCase(),
      shamcashQrAsset: j['shamcash_qr'] is String ? '$dir/${j['shamcash_qr']}' : null,
      screenThemes: [
        for (final t in (j['screen_themes'] as List?) ?? const [])
          if (t is Map && t['id'] is String) ('${t['id']}', '${t['name_ar'] ?? t['id']}'),
      ],
    );
  }

  static Future<ShopConfig> load({AssetBundle? bundle, String shopId = Env.shop}) async {
    final b = bundle ?? rootBundle;
    var dir = 'shops/$shopId';
    String raw;
    try {
      raw = await b.loadString('$dir/shop.json');
    } on FlutterError {
      // Only the shop's own folder is in its app: a Saudi one is in saudi/.
      dir = 'saudi/$shopId';
      raw = await b.loadString('$dir/shop.json');
    }
    return ShopConfig.fromJson(shopId, (jsonDecode(raw) as Map).cast<String, Object?>(), dir: dir);
  }
}
