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

  /// «غروب» and «ليلي»: light words on dark cards.
  final bool dark;

  /// Fill of the dark pills and boxes (karat pill, icon boxes): the dark brown
  /// [value] by day, the gold [primary] in the dark looks.
  Color get ink => dark ? primary : value;

  /// Words and icons on [ink].
  Color get onInk => dark ? onPrimary : const Color(0xFFF7F3ED);

  /// «دين» / «مرتجع» and «مدفوع» tags, and the warning boxes.
  Color get debtBg => dark ? const Color(0xFF52271F) : const Color(0xFFF3E3D6);
  Color get debtFg => dark ? const Color(0xFFF6CBB8) : const Color(0xFF6B2E1F);
  Color get paidBg => dark ? const Color(0xFF2F3D26) : const Color(0xFFE5EAD9);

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

  /// «غروب»: dark burnt burgundy (solid, no gradients).
  static const dusk = ShopColors(
    dark: true,
    bg: Color(0xFF2A0F16),
    card: Color(0xFF36151E),
    line: Color(0xFF592A34),
    soft: Color(0xFF431C26),
    text: Color(0xFFF4E7E2),
    label: Color(0xFFC9A8A6),
    value: Color(0xFFEFD3AE),
    primary: Color(0xFFD4AF5A),
    primaryPress: Color(0xFFC29C48),
    danger: Color(0xFFF0907A),
    ok: Color(0xFFA9C77C),
    onPrimary: Color(0xFF2A0F16),
  );

  /// «ليلي»: charcoal.
  static const night = ShopColors(
    dark: true,
    bg: Color(0xFF1E1D1B),
    card: Color(0xFF282624),
    line: Color(0xFF3D3A36),
    soft: Color(0xFF33302D),
    text: Color(0xFFF3EEE6),
    label: Color(0xFFB8AFA3),
    value: Color(0xFFE9E2D6),
    primary: Color(0xFFD4AF5A),
    primaryPress: Color(0xFFB8963F),
    danger: Color(0xFFE58A75),
    ok: Color(0xFF9DBF6E),
    onPrimary: Color(0xFF1E1D1B),
  );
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
    this.hubUrl = '',
    this.hubKey = '',
    this.screenThemes = const [],
    this.shamcashQrAsset,
    this.invoiceMessage,
  });

  /// The shop's Sham Cash receive-code image (shop.json `shamcash_qr`), shown
  /// when «شام كاش» is picked as a payment method. Null = not shown.
  final String? shamcashQrAsset;

  /// Themes of the shop's TV price screen (shop.json `screen_themes`, id +
  /// Arabic name). Empty = the shop has no screen, so no picker is shown.
  final List<(String, String)> screenThemes;

  /// The words that go into the WhatsApp message box beside the invoice image
  /// (shop.json `invoice_message`, `{name}` = the customer). Null = the short
  /// «فاتورة: name · item» caption.
  final String? invoiceMessage;

  /// [invoiceMessage] for one customer. Without a name the greeting line (the
  /// one holding `{name}`) is left out. Null when the shop has no message.
  String? invoiceMessageFor(String? customerName) {
    final message = invoiceMessage;
    if (message == null) return null;
    final name = customerName?.trim() ?? '';
    if (name.isNotEmpty) return message.replaceAll('{name}', name);
    return message.split('\n').where((l) => !l.contains('{name}')).join('\n').trim();
  }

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

  /// Developer's hub «قاعدة البيانات» (`hub_url` / `hub_key`, publishable key).
  /// When set, the app asks it (`shop_gate`) whether the developer still has
  /// access to this shop's Supabase; if not, data entry stops (read-only).
  final String hubUrl, hubKey;
  bool get hasHub => hubUrl.isNotEmpty && hubKey.isNotEmpty;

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
      hubUrl: (j['hub_url'] as String?) ?? '',
      hubKey: (j['hub_key'] as String?) ?? '',
      invoiceMessage: j['invoice_message'] as String?,
      shamcashQrAsset: j['shamcash_qr'] is String ? '$dir/${j['shamcash_qr']}' : null,
      screenThemes: [
        for (final t in (j['screen_themes'] as List?) ?? const [])
          if (t is Map && t['id'] is String) ('${t['id']}', '${t['name_ar'] ?? t['id']}'),
      ],
    );
  }

  static Future<ShopConfig> load({AssetBundle? bundle, String shopId = Env.shop}) async {
    final raw = await (bundle ?? rootBundle).loadString('shops/$shopId/shop.json');
    return ShopConfig.fromJson(shopId, (jsonDecode(raw) as Map).cast<String, Object?>());
  }
}
