/// «تجربة · باقي N أيام» in «الإعدادات» (Saudi base app) and the price
/// card's dollar-line switch (owner, 2026-12-28).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/settings/widgets/trial_chip.dart';

void main() {
  test('days left of a trial, 0 on its last day; nothing for a paid copy', () {
    const trial = LicenseInfo(type: LicenseType.until, until: '2027-01-02', plan: 'trial');
    expect(trial.trialDaysLeft('2026-12-28'), 5);
    expect(trial.trialDaysLeft('2027-01-01'), 1);
    expect(trial.trialDaysLeft('2027-01-02'), 0);
    expect(trial.trialDaysLeft('2027-01-05'), 0);
    expect(const LicenseInfo(type: LicenseType.until, until: '2027-01-02', plan: 'basic').trialDaysLeft('2026-12-28'), isNull);
    expect(const LicenseInfo(plan: 'trial').trialDaysLeft('2026-12-28'), isNull, reason: 'a trial with no end date');
  });

  test('the chip words', () {
    expect(trialChipText(5), 'تجربة · باقي 5 أيام');
    expect(trialChipText(1), 'تجربة · باقي 1 يوم');
    expect(trialChipText(0), 'تجربة · ينتهي اليوم');
  });

  test('the dollar line under the lira is on until switched off', () {
    const s = ShopSettings();
    expect(s.showUsdHint, isTrue);
    expect(s.withUsdHint(false).showUsdHint, isFalse);
    expect(s.withUsdHint(false).withUsdHint(true).showUsdHint, isTrue);
  });
}
