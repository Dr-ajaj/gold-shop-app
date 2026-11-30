import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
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
              ListRow(title: 'الزبون', trailing: Text('#${shop.customerNo} · ${shop.owner} · ${shop.nameAr}', key: const ValueKey('aboutCustomer'), style: TextStyle(fontSize: 13, color: c.label))),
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
                const SizedBox(height: 8),
                Text(url, textDirection: TextDirection.ltr, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: c.label)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// تحديث التطبيق: reads latest.json from GitHub Pages and compares versions.
class UpdatePage extends ConsumerWidget {
  const UpdatePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final status = ref.watch(updateStatusProvider);
    final version = ref.watch(appVersionProvider);
    return SubPage(
      title: 'تحديث التطبيق',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShopCard(
            child: status.when(
              loading: () => const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator())),
              error: (_, _) => Text('تعذّر الاتصال، جرّب لاحقاً', style: TextStyle(color: c.danger)),
              data: (r) => switch (r) {
                UpdateAvailable(:final info) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [const TagPill('تحديث متوفر', kind: TagKind.paid), const Spacer(), Text('v${info.version}', textDirection: TextDirection.ltr, style: numberStyle(c, size: 16))]),
                    const SizedBox(height: 10),
                    Text('الإصدار الحالي: v$version', style: TextStyle(fontSize: 13, color: c.label)),
                    if (info.downloadUrl != null || info.pageUrl != null) ...[
                      const SizedBox(height: 12),
                      PillButton('تنزيل التحديث', block: true, onPressed: () => launchUrl(Uri.parse(info.downloadUrl ?? info.pageUrl!), mode: LaunchMode.externalApplication)),
                      const SizedBox(height: 10),
                      PillButton('مشاركة رابط التنزيل', kind: BtnKind.wa, block: true, onPressed: () => SharePlus.instance.share(ShareParams(text: info.downloadUrl ?? info.pageUrl!))),
                      const SizedBox(height: 10),
                      PillButton(
                        'نسخ الرابط',
                        kind: BtnKind.ghost,
                        block: true,
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: info.downloadUrl ?? info.pageUrl!));
                          if (context.mounted) showToast(context, 'تم النسخ ✓');
                        },
                      ),
                    ],
                  ],
                ),
                UpToDate(:final version) => Row(children: [Icon(Icons.check_circle_outline, color: c.ok), const SizedBox(width: 8), Text('عندك آخر إصدار · v$version', key: const ValueKey('upToDate'))]),
                UpdateUnknown(:final reasonAr) => Text(reasonAr, key: const ValueKey('updateUnknown'), style: TextStyle(color: c.label)),
              },
            ),
          ),
          PillButton('إعادة التحقق', kind: BtnKind.ghost, block: true, onPressed: () => ref.invalidate(updateStatusProvider)),
        ],
      ),
    );
  }
}
