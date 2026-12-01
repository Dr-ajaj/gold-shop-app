/// sp-today («الليرة اليوم») US dollar page → USD/SYP (new) buy/sell.
library;

import '../prices.dart';
import 'telegram_fx.dart';

class SpTodayFxParser {
  const SpTodayFxParser();

  /// Live USD rate page (general / Damascus market).
  static final page = Uri.parse('https://sp-today.com/en/currency/us-dollar');

  static final _noise = RegExp(r'<!--.*?-->|<script.*?</script>|<style.*?</style>', dotAll: true);
  static final _tags = RegExp(r'<[^>]+>');
  static final _num = r'([\d,]+(?:\.\d+)?)';

  /// Header card: «Buy 159.00 SYP (new) … Sell 159.75 SYP (new)».
  static final _card = RegExp('Buy\\s*$_num\\s*SYP \\(new\\).{0,120}?Sell\\s*$_num\\s*SYP \\(new\\)', dotAll: true);

  /// FAQ sentence: «… is 159.00 new SYP (…) for buying and 159.75 new SYP (…) for selling».
  static final _faq = RegExp('$_num new SYP[^.]{0,40}?for buying and $_num new SYP');

  /// [FxOk] or [FxFormatError] (never [FxMissing]).
  FxParse parse(String html) {
    final t = html.replaceAll(_noise, ' ').replaceAll(_tags, ' ').replaceAll('&nbsp;', ' ').replaceAll(RegExp(r'\s+'), ' ');
    for (final re in [_card, _faq]) {
      final m = re.firstMatch(t);
      if (m == null) continue;
      final buy = double.tryParse(m.group(1)!.replaceAll(',', ''));
      final sell = double.tryParse(m.group(2)!.replaceAll(',', ''));
      if (buy == null || sell == null || buy <= 0 || sell <= 0 || sell < buy || sell > 100000) continue;
      return FxOk(FxRate(buy: buy, sell: sell));
    }
    return const FxFormatError();
  }
}
