/// «تجربة · باقي 5 أيام»: the slim chip beside the name in the profile card
/// of «الإعدادات» while the shop's copy is a trial (Saudi base app only; his
/// word, 2026-12-28). It replaces the old «مجانية · باقي» badge on the home
/// header. Last day: «تجربة · ينتهي اليوم».
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_core/gold_core.dart' show tr, dayUnit;
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart' show HomeShop, LicenseInfo;
import 'package:gold_shop_app/data/providers.dart' show licenseServiceProvider, licenseStateProvider, todayProvider;

/// The chip's words for [days] left (0 = the last day).
String trialChipText(int days) => days <= 0 ? tr('تجربة · ينتهي اليوم') : tr('تجربة · باقي {0} {1}', [days, dayUnit(days)]);

class TrialChip extends ConsumerWidget {
  const TrialChip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!HomeShop.saudi) return const SizedBox.shrink();
    final license = ref.watch(licenseStateProvider).value?.info ?? ref.watch(licenseServiceProvider).current.info ?? LicenseInfo.permanent;
    final days = license.trialDaysLeft(ref.watch(todayProvider));
    if (days == null) return const SizedBox.shrink();
    final c = context.shop;
    final text = trialChipText(days);
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: Container(
        key: const ValueKey('trialChip'),
        height: 22,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(color: c.soft, borderRadius: BorderRadius.circular(999), border: Border.all(color: c.line, width: .5)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 6, height: 6, decoration: BoxDecoration(shape: BoxShape.circle, color: days <= 1 ? c.danger : c.primary)),
            const SizedBox(width: 6),
            Text(text, maxLines: 1, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: c.value, height: 1.1)),
          ],
        ),
      ),
    );
  }
}
