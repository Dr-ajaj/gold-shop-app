import 'package:gold_core/gold_core.dart' show tr;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart' show LicenseInfo, LicenseType;
import 'package:gold_shop_app/data/providers.dart' show authServiceProvider, licenseServiceProvider, licenseStateProvider;
import 'package:gold_shop_app/data/showcase.dart';
import '../data/update_service.dart';
import '../settings_providers.dart';
import '../widgets/kit.dart';

/// حول التطبيق: version, customer, download-page QR.
class AboutPage extends ConsumerWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final shop = ref.watch(shopConfigProvider);
    final version = ref.watch(appVersionProvider);
    final url = downloadPageUrl(shop.shopId);
    // «حساب العرض»: the real owner's name is not shown to visitors.
    final showcase = ref.watch(authServiceProvider).current.user?.email == Showcase.email;
    final ownerName = showcase ? tr('نسخة عرض') : (shop.owner.isNotEmpty ? shop.owner : shop.nameAr);
    // The copy's kind from the license the server last gave (trial / monthly / permanent).
    final license = ref.watch(licenseStateProvider).value?.info ?? ref.watch(licenseServiceProvider).current.info ?? LicenseInfo.permanent;
    final until = license.type == LicenseType.until ? license.until : null;
    final kind = until == null ? license.copyKindAr : tr('{0} · حتى {1}', [license.copyKindAr, '\u2066$until\u2069']);
    return SubPage(
      title: tr('حول التطبيق'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShopCard(
            padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
            child: Column(
              children: [
                SizedBox(width: 180, height: 110, child: Image.asset(shop.logoAsset, fit: BoxFit.contain, errorBuilder: (_, _, _) => const SizedBox())),
                const SizedBox(height: 10),
                Text('${shop.nameAr} · ${shop.nameEn.toUpperCase()}', style: TextStyle(fontFamily: AppFonts.heading, fontSize: 20, color: c.value)),
                Text(tr(shop.taglineAr), style: TextStyle(fontSize: 13, color: c.label)),
              ],
            ),
          ),
          ListCard(
            children: [
              ListRow(title: tr('الإصدار'), trailing: Text('v$version', key: const ValueKey('aboutVersion'), textDirection: TextDirection.ltr, style: numberStyle(c, size: 14, weight: FontWeight.w500))),
              ListRow(title: tr('المالك: {0}', [ownerName]), trailing: Text('#${shop.customerNo}', key: const ValueKey('aboutCustomer'), style: TextStyle(fontSize: 13, color: c.label))),
              ListRow(title: tr('النوع'), trailing: Text(kind, key: const ValueKey('aboutKind'), style: TextStyle(fontSize: 13, color: c.label))),
            ],
          ),
          ShopCard(
            child: Column(
              children: [
                CardTitle(tr('صفحة تنزيل التطبيق')),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.line, width: .5)),
                  child: QrImageView(
                    key: const ValueKey('downloadQr'),
                    data: url,
                    size: 200,
                    backgroundColor: Colors.white,
                    eyeStyle: QrEyeStyle(eyeShape: QrEyeShape.square, color: c.text),
                    dataModuleStyle: QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: c.text),
                    semanticsLabel: 'QR: $url',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
