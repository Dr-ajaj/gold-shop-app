/// Fonts and logo needed to draw the PDF (bundled in the app assets).
library;

import 'package:flutter/services.dart';

import '../../core/config/shop_config.dart';

/// Font files declared in pubspec.yaml.
abstract final class FontAssets {
  static const regular = 'assets/fonts/IBMPlexSansArabic-Regular.ttf';
  static const medium = 'assets/fonts/IBMPlexSansArabic-Medium.ttf';
  static const bold = 'assets/fonts/IBMPlexSansArabic-Bold.ttf';
  static const naskh = 'assets/fonts/NotoNaskhArabic-Variable.ttf';
}

/// Raw bytes of everything the exporters embed.
class ExportAssets {
  const ExportAssets({
    required this.regular,
    required this.medium,
    required this.bold,
    required this.naskh,
    this.logo,
  });

  final ByteData regular, medium, bold, naskh;

  /// Shop logo PNG; null → the shop name is drawn in Noto Naskh instead.
  final Uint8List? logo;

  static Future<ExportAssets> load(ShopConfig shop, {AssetBundle? bundle}) async {
    final b = bundle ?? rootBundle;
    Future<ByteData> font(String p) => b.load(p);
    Uint8List? logo;
    try {
      // An emblem without the name: the exports write the shop's name instead.
      logo = shop.logoName ? null : (await b.load(shop.logoAsset)).buffer.asUint8List();
    } catch (_) {
      logo = null;
    }
    return ExportAssets(
      regular: await font(FontAssets.regular),
      medium: await font(FontAssets.medium),
      bold: await font(FontAssets.bold),
      naskh: await font(FontAssets.naskh),
      logo: logo,
    );
  }
}
