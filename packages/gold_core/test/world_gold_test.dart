import 'package:gold_core/gold_core.dart';
import 'package:test/test.dart';

void main() {
  const p = WorldGoldParser();
  test('gram price per karat from the ounce price', () {
    final r = p.parse('{"spot_usd_oz": 3110.34768, "per_gram_usd": 100}') as GoldOk;
    expect(r.byKarat.keys, karats);
    expect(r.byKarat[24]!.usdSell, 100);
    expect(r.byKarat[21]!.usdSell, 87.5);
    expect(r.byKarat[18]!.usdBuy, 75);
  });
  test('a broken or absurd answer is refused', () {
    for (final b in ['<html>', '{}', '[]', '{"spot_usd_oz": 0}', '{"spot_usd_oz": null}', '{"spot_usd_oz": 12}', '{"spot_usd_oz": 9e9}']) {
      expect(p.parse(b), isA<GoldFormatError>(), reason: b);
    }
  });
}
