import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';

/// New lira only (user, 2026-12-21): a shop that once saved «قديمة» or
/// «الاثنتين» still opens in the new lira, and nothing else in its settings moves.
void main() {
  for (final stored in ['old', 'both', 'new', null]) {
    test('stored lira_mode $stored shows the new lira', () {
      final kv = <String, Object?>{
        'lira_mode': ?stored,
        'conv_side': 'buy',
        'manual_fx': {'buy': 118.5, 'sell': 119.0},
        'display_currency': 'SYP',
      };
      final s = ShopSettings.fromKv(kv);
      expect(s.liraMode, LiraMode.newLira);
      expect(liraText(928.5, s.liraMode), '928.5 ل.س جديدة');
      expect(s.extra.containsKey('lira_mode'), isFalse);

      final out = s.toKv();
      expect(out['lira_mode'], 'new');
      expect(out['conv_side'], 'buy');
      expect(out['manual_fx'], {'buy': 118.5, 'sell': 119.0});
      expect(out['display_currency'], 'SYP');
    });
  }
}
