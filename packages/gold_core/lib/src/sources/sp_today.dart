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

  /// Page URL for a karat (placeholder — confirm against the live site).
  static Uri pageFor(int karat) => Uri.parse('https://sp-today.com/en/gold/$karat');

  @override
  GoldParse parse(Map<int, String> htmlByKarat) =>
      const GoldFormatError('sp-today parser not implemented yet');
}
