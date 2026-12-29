import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/showcase.dart' show saudiModeProvider;
import 'package:material_ui/material_ui.dart';

import '../../diamond/shop_currency.dart';
import '../widgets/kit.dart';

/// Null unless the server opened the switch for this shop.
final daySummaryProvider = Provider<DaySummaryService?>(
  (ref) => ref.watch(featureOpenProvider(Features.daySummary)) ? ref.watch(dataBackendProvider).daySummary : null,
);

final daySummaryPrefsProvider = FutureProvider.autoDispose<DaySummaryPrefs?>((ref) async => ref.watch(daySummaryProvider)?.read());

/// «10:00 مساءً».
String dayHour(int h) {
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return h < 12 ? tr('{0}:00 صباحًا', [h12]) : tr('{0}:00 مساءً', [h12]);
}

/// «رسالة نهاية اليوم»: the owner switches the daily notification and picks
/// its hour.
class DaySummaryPage extends ConsumerStatefulWidget {
  const DaySummaryPage({super.key});

  @override
  ConsumerState<DaySummaryPage> createState() => _DaySummaryPageState();
}

class _DaySummaryPageState extends ConsumerState<DaySummaryPage> {
  bool _busy = false;

  Future<void> _save(bool enabled, int hour) async {
    final svc = ref.read(daySummaryProvider);
    if (svc == null || _busy) return;
    setState(() => _busy = true);
    try {
      await svc.save(enabled, hour);
      keepShopCurrency(ref);
      ref.invalidate(daySummaryPrefsProvider);
      await ref.read(daySummaryPrefsProvider.future);
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickHour(DaySummaryPrefs p) async {
    final h = await showShopSheet<int>(
      context,
      (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          SheetTitle(tr('وقت الإرسال')),
          for (var h = 12; h < 24; h++)
            ListTile(
              key: ValueKey('hour_$h'),
              title: Text(dayHour(h), textAlign: TextAlign.center),
              trailing: h == p.hour ? Icon(Icons.check, color: ctx.shop.primary) : null,
              onTap: () => Navigator.pop(ctx, h),
            ),
        ],
      ),
    );
    if (h != null && h != p.hour) await _save(p.enabled, h);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final prefs = ref.watch(daySummaryPrefsProvider);
    final p = prefs.value;
    final push = ref.watch(pushServiceProvider);
    final small = TextStyle(fontSize: 13, color: c.label);
    return SubPage(
      // «ملخص اليوم» in the Saudi base app (his word, 2026-12-28).
      title: ref.watch(saudiModeProvider) ? tr('ملخص اليوم') : tr('رسالة نهاية اليوم'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (p == null)
            ShopCard(child: Text(prefs.hasError ? tr('الخدمة لم تُفعَّل على الخادم بعد') : tr('جارٍ التحميل…'), style: small))
          else ...[
            ShopCard(
              padding: EdgeInsets.zero,
              child: ToggleRow(
                title: tr('أرسل لي ملخص اليوم'),
                subtitle: tr('إشعار واحد كل يوم، للمالك فقط'),
                value: p.enabled,
                onChanged: _busy ? null : (v) => _save(v, p.hour),
              ),
            ),
            ShopCard(
              padding: EdgeInsets.zero,
              child: InkWell(
                key: const ValueKey('daySummaryHour'),
                onTap: _busy ? null : () => _pickHour(p),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
                  child: Row(
                    children: [
                      Expanded(child: Text(tr('وقت الإرسال'), style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 16))),
                      Text(dayHour(p.hour), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                    ],
                  ),
                ),
              ),
            ),
            if (push == null)
              ShopCard(child: Text(tr('الإشعارات غير متاحة على هذا الجهاز، وتصلك على نسخة الويب.'), style: small))
            else if (push.permission != 'granted')
              ShopCard(
                child: PillButton(
                  tr('فعّل الإشعارات على هذا الجهاز'),
                  onPressed: () async {
                    await push.enable();
                    if (mounted) setState(() {});
                  },
                ),
              ),
            ShopCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(tr('مثال على الإشعار'), style: small),
                  const SizedBox(height: 10),
                  Text(tr('ملخص اليوم'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  const SizedBox(height: 6),
                  Text(
                    // The Syrian market of the Saudi base: its own words and the lira (v200).
                    tx(
                      HomeShop.saudi ? 'المبيعات: 6 · الوزن: 48.20 غ · المستلم: 642,700 ل.س\nالصندوق: ناقص 4,500 ل.س' : 'المبيعات: 6 · الوزن: 48.20 جم · المستلم: 21430.00 ر.س\nالصندوق: ناقص 150.00 ر.س',
                      'المبيعات: 6 · الوزن: 48.20 جم · المستلم: 21430.00 ر.س\nالصندوق: ناقص 150.00 ر.س',
                    ),
                    style: const TextStyle(fontSize: 14, height: 1.8)),
                ],
              ),
            ),
            Text(tr('إذا لم يُغلق الصندوق يُكتب: «الصندوق: لم يُغلق اليوم».'), style: small),
          ],
        ],
      ),
    );
  }
}
