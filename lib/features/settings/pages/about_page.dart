import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_core/gold_core.dart' show tx;
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/providers.dart' show authServiceProvider;
import 'package:gold_shop_app/data/showcase.dart';
import '../data/update_service.dart';
import '../widgets/update_sheet.dart';
import '../settings_providers.dart';
import '../widgets/kit.dart';

/// حول التطبيق: version, customer, download-page QR.
class AboutPage extends ConsumerStatefulWidget {
  const AboutPage({super.key});

  @override
  ConsumerState<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends ConsumerState<AboutPage> {
  bool _checking = false;
  UpdateResult? _result;

  Future<void> _check() async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _result = null;
    });
    final shop = ref.read(shopConfigProvider);
    final r = await ref.read(updateCheckerProvider).check(shopId: shop.shopId, currentVersion: ref.read(appVersionProvider), currentBuild: ref.read(appBuildProvider));
    if (!mounted) return;
    setState(() {
      _checking = false;
      _result = r;
    });
    ref.invalidate(updateStatusProvider);
  }

  @override
  Widget build(BuildContext context) {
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
          PillButton(_checking ? tx('جارٍ التحقق…', 'جارٍ التحقق…') : 'تحقق من التحديثات', key: const ValueKey('aboutCheck'), kind: BtnKind.ghost, block: true, onPressed: _checking ? null : _check),
          if (_checking) const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator())),
          if (_result != null) _CheckResult(result: _result!, version: version),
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

/// Outcome of «تحقق من التحديثات»: update, up to date (+ soft «coming soon» hint) or error.
class _CheckResult extends StatelessWidget {
  const _CheckResult({required this.result, required this.version});
  final UpdateResult result;
  final String version;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return ShopCard(
      child: switch (result) {
        UpdateAvailable(:final info) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [const TagPill('تحديث متوفر', kind: TagKind.paid), const Spacer(), Text('v${info.version}', key: const ValueKey('aboutNewVersion'), textDirection: TextDirection.ltr, style: numberStyle(c, size: 16))]),
            const SizedBox(height: 6),
            Text('الإصدار الحالي: v$version', style: TextStyle(fontSize: 13, color: c.label)),
            if (info.downloadUrl != null || info.pageUrl != null) ...[
              const SizedBox(height: 12),
              PillButton('تنزيل التحديث', block: true, onPressed: () => showUpdateSheet(context, info)),
            ],
          ],
        ),
        UpToDate(:final comingSoon) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [Icon(Icons.check_circle_outline, color: c.ok), const SizedBox(width: 8), Text(tx('عندك آخر إصدار · v$version', 'لديك أحدث إصدار · v$version'), key: const ValueKey('aboutUpToDate'))]),
            const SizedBox(height: 10),
            Text(tx('نعمل على ميزات جديدة ستتوفر قريباً:', 'نعمل على ميزات جديدة ستتوفر قريباً:'), key: const ValueKey('comingSoonTitle'), style: TextStyle(fontSize: 13, color: c.label)),
            const SizedBox(height: 4),
            for (final t in comingSoon) Padding(padding: const EdgeInsets.only(top: 2), child: Text('• $t', style: TextStyle(fontSize: 13, color: c.label))),
          ],
        ),
        UpdateUnknown(:final reasonAr) => Text(reasonAr, key: const ValueKey('aboutCheckError'), style: TextStyle(color: c.danger)),
      },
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
              error: (_, _) => Text(tx('تعذّر الاتصال، جرّب لاحقاً', 'تعذّر الاتصال، حاول لاحقاً'), style: TextStyle(color: c.danger)),
              data: (r) => switch (r) {
                UpdateAvailable(:final info) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [const TagPill('تحديث متوفر', kind: TagKind.paid), const Spacer(), Text('v${info.version}', textDirection: TextDirection.ltr, style: numberStyle(c, size: 16))]),
                    const SizedBox(height: 10),
                    Text('الإصدار الحالي: v$version', style: TextStyle(fontSize: 13, color: c.label)),
                    if (info.downloadUrl != null || info.pageUrl != null) ...[
                      const SizedBox(height: 12),
                      PillButton('تنزيل التحديث', block: true, onPressed: () => showUpdateSheet(context, info)),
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
                UpToDate(:final version) => Row(children: [Icon(Icons.check_circle_outline, color: c.ok), const SizedBox(width: 8), Text(tx('عندك آخر إصدار · v$version', 'لديك أحدث إصدار · v$version'), key: const ValueKey('upToDate'))]),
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
