import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/providers.dart' show authServiceProvider;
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
    final paid = ref.watch(freeExpiryProvider).value == null;
    final url = downloadPageUrl(shop.shopId);
    // «حساب العرض»: the real owner's name is not shown to visitors.
    final showcase = ref.watch(authServiceProvider).current.user?.email == Showcase.email;
    final ownerName = showcase ? 'نسخة عرض' : (shop.owner.isNotEmpty ? shop.owner : shop.nameAr);
    return SubPage(
      title: 'حول التطبيق',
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
                Text(shop.taglineAr, style: TextStyle(fontSize: 13, color: c.label)),
              ],
            ),
          ),
          ListCard(
            children: [
              ListRow(title: 'الإصدار', trailing: Text('v$version', key: const ValueKey('aboutVersion'), textDirection: TextDirection.ltr, style: numberStyle(c, size: 14, weight: FontWeight.w500))),
              ListRow(title: 'المالك: $ownerName', trailing: Text('#${shop.customerNo}', key: const ValueKey('aboutCustomer'), style: TextStyle(fontSize: 13, color: c.label))),
              ListRow(title: 'النوع', trailing: Text(paid ? 'نسخة مدفوعة' : 'نسخة مجانية (SideStore)', style: TextStyle(fontSize: 13, color: c.label))),
            ],
          ),
          ShopCard(
            child: Column(
              children: [
                const CardTitle('صفحة تنزيل التطبيق'),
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
