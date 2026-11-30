/// sp-today («الليرة اليوم») per-karat gold page — interface + stub.
///
/// The real HTML parser is written once the live page markup is captured;
/// until then [SpTodayGoldParser.parse] reports a format error so the app
/// keeps the last saved prices and shows «تغيّر شكل المصدر — حدّث التطبيق».
library;

import '../prices.dart';

sealed class GoldParse {
  const GoldParse();
}

class GoldOk extends GoldParse {
  const GoldOk(this.byKarat);
  final Map<int, KaratPrice> byKarat;
}

class GoldFormatError extends GoldParse {
  const GoldFormatError([this.detail = '']);
  final String detail;
}

/// Anything that turns a fetched page into gram prices (USD) per karat.
abstract interface class GoldPageParser {
  /// [htmlByKarat]: karat → raw HTML of that karat's page.
  GoldParse parse(Map<int, String> htmlByKarat);
}

/// Fetching is done by the app (http client), parsing here (pure Dart).
abstract interface class GoldPriceSource {
  Future<GoldParse> fetch();
}

class SpTodayGoldParser implements GoldPageParser {
  const SpTodayGoldParser();

  /// One USD page lists every karat (24/22/21/18/14) with buy/sell.
  static final page = Uri.parse('https://sp-today.com/en/gold/21k/usd');

  /// Kept for older callers: every karat is on [page].
  static Uri pageFor(int karat) => page;

  static final _comment = RegExp(r'<!--.*?-->', dotAll: true);
  static final _card = RegExp(
    r'<h3[^>]*>\s*(\d{2})\s*K\s*</h3>(.{0,1500}?)</a>',
    dotAll: true,
    caseSensitive: false,
  );
  static final _usd = RegExp(r'\$\s*([\d,]+(?:\.\d+)?)');

  @override
  GoldParse parse(Map<int, String> htmlByKarat) {
    final out = <int, KaratPrice>{};
    for (final html in htmlByKarat.values) {
      out.addAll(parseHtml(html));
    }
    final missing = karats.where((k) => !out.containsKey(k)).toList();
    if (out.isEmpty || missing.contains(21)) {
      return GoldFormatError('karats missing: $missing');
    }
    return GoldOk(out);
  }

  /// Tolerant scan of the karat cards; ignores anything it can't read.
  static Map<int, KaratPrice> parseHtml(String html) {
    final t = html.replaceAll(_comment, '');
    final out = <int, KaratPrice>{};
    for (final m in _card.allMatches(t)) {
      final k = int.parse(m.group(1)!);
      if (!karats.contains(k) || out.containsKey(k)) continue;
      final v = _usd.allMatches(m.group(2)!).map((x) => double.tryParse(x.group(1)!.replaceAll(',', ''))).toList();
      if (v.length < 2 || v[0] == null || v[1] == null) continue;
      final buy = v[0]!, sell = v[1]!;
      if (buy <= 0 || sell <= 0 || buy > 10000 || sell < buy) continue;
      out[k] = KaratPrice(usdBuy: buy, usdSell: sell);
    }
    return out;
  }
}
