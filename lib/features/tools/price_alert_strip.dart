/// «تنبيه حركة السعر» on the home screen: one slim line for each limit the
/// live price has crossed. Hidden while nothing is crossed or the shop's tool
/// is closed. A tap opens the prices settings (owner / manager).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/settings/pages/prices_page.dart';
import 'package:material_ui/material_ui.dart';

/// Limits crossed now, by the sell price (the one the limits are set on).
final priceAlertHitsProvider = Provider<List<PriceHit>>((ref) {
  if (!ref.watch(featureOpenProvider(Features.priceAlerts))) return const [];
  final alerts = ref.watch(shopSettingsProvider.select((s) => s.value?.priceAlerts ?? const <int, PriceAlert>{}));
  if (alerts.isEmpty) return const [];
  final ps = ref.watch(pricesStateProvider).value;
  if (ps == null) return const [];
  return priceAlertHits(alerts, {for (final k in alerts.keys) k: ?ps.usdPerGram(k, Side.sell)});
});

String _num(double v) => v == v.truncateToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

/// «⬆ عيار 21 صار 110.20 $ فوق حدّك 109».
String priceHitText(PriceHit h) =>
    tr('{0} عيار {1} {2} \u2066{3}\u2069 {4} {5} حدّك \u2066{6}\u2069', [h.up ? '⬆' : '⬇', h.karat, tx('أصبح', 'أصبح'), LocalCur.n2(h.price), LocalCur.sym, h.up ? tx('فوق', 'أعلى من') : tx('تحت', 'أقل من'), LocalCur.on ? LocalCur.n2(h.limit) : _num(h.limit)]);

class PriceAlertStrip extends ConsumerWidget {
  const PriceAlertStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hits = ref.watch(priceAlertHitsProvider);
    if (hits.isEmpty) return const SizedBox.shrink();
    final c = context.shop;
    final canOpen = ref.watch(currentRoleProvider)?.canEditSettings ?? false;
    void open() => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PricesPage()));
    return Semantics(
      liveRegion: true,
      container: true,
      child: Padding(
        key: const ValueKey('priceAlertStrip'),
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final h in hits)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Material(
                  // Up: the shop's gold tone; down: the danger tone.
                  color: Color.alphaBlend((h.up ? c.primary : c.danger).withValues(alpha: .14), c.card),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                    side: BorderSide(color: (h.up ? c.primary : c.danger).withValues(alpha: .5), width: .5),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: canOpen ? open : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              priceHitText(h),
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: h.up ? c.primaryPress : c.danger),
                            ),
                          ),
                          if (canOpen) Icon(Icons.chevron_left, size: 18, color: c.label),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
