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
  });

  final Color bg, card, line, text, label, value, primary, primaryPress, soft, danger, ok;

  static Color _hex(Object? v, String fallback) {
    final s = ((v as String?) ?? fallback).replaceFirst('#', '');
    return Color(int.parse(s.length == 6 ? 'FF$s' : s, radix: 16));
  }

  factory ShopColors.fromJson(Map<String, Object?> j) => ShopColors(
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
  );

  /// Ivory palette of customer #1 (fallback).
  static final ivory = ShopColors.fromJson(const {});
}

/// White-label config loaded from `shops/<SHOP>/shop.json`.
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
  });

  final String shopId, nameAr, nameEn, owner, taglineAr;
  final int customerNo;
  final ShopColors colors;

  /// Asset paths, e.g. `shops/dar_dahab/logo.png`.
  final String logoAsset, logoMaskAsset;
  final String supabaseUrl;

  /// `--dart-define=SUPABASE_ANON_KEY` if given, else `supabase_anon_key` of shop.json.
  final String supabaseAnonKey;

  /// Show the Google sign-in button (provider must be enabled on Supabase).
  final bool googleEnabled;

  bool get hasBackend => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

  factory ShopConfig.fromJson(String shopId, Map<String, Object?> j) {
    final dir = 'shops/$shopId';
    return ShopConfig(
      shopId: shopId,
      nameAr: j['name_ar'] as String,
      nameEn: (j['name_en'] as String?) ?? shopId,
      customerNo: (j['customer_no'] as num?)?.toInt() ?? 0,
      owner: (j['owner'] as String?) ?? '',
      taglineAr: (j['tagline_ar'] as String?) ?? 'حسابات المبيعات والمشتريات',
      colors: ShopColors.fromJson((j['colors'] as Map?)?.cast<String, Object?>() ?? const {}),
      logoAsset: '$dir/${(j['logo'] as String?) ?? 'logo.png'}',
      logoMaskAsset: '$dir/${(j['logo_mask'] as String?) ?? 'logo_mask.png'}',
      supabaseUrl: Env.supabaseUrl.isNotEmpty ? Env.supabaseUrl : (j['supabase_url'] as String?) ?? '',
      supabaseAnonKey: Env.supabaseAnonKey.isNotEmpty ? Env.supabaseAnonKey : (j['supabase_anon_key'] as String?) ?? '',
      googleEnabled: (j['google_enabled'] as bool?) ?? false,
    );
  }

  static Future<ShopConfig> load({AssetBundle? bundle, String shopId = Env.shop}) async {
    final raw = await (bundle ?? rootBundle).loadString('shops/$shopId/shop.json');
    return ShopConfig.fromJson(shopId, (jsonDecode(raw) as Map).cast<String, Object?>());
  }
}
