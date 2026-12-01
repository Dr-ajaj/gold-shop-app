import 'dart:io';

import 'package:gold_core/gold_core.dart';
import 'package:test/test.dart';

/// Fixture path that works from the package dir and from the repo root.
String _fixture(String name) {
  const rel = 'test/fixtures';
  final base = Directory(rel).existsSync() ? rel : 'packages/gold_core/$rel';
  return '$base/$name';
}

void main() {
  test('sp-today USD page: every karat buy/sell', () {
    final html = File(_fixture('sp_today_21k_usd.html')).readAsStringSync();
    final r = const SpTodayGoldParser().parse({21: html});
    expect(r, isA<GoldOk>());
    final g = (r as GoldOk).byKarat;
    expect(g.keys.toSet(), containsAll([24, 22, 21, 18, 14]));
    expect(g[21]!.usdBuy, 103.00);
    expect(g[21]!.usdSell, 105.00);
    expect(g[24]!.usdSell, 120.50);
  });

  test('sp-today changed markup → format error', () {
    expect(const SpTodayGoldParser().parse({21: '<html><p>redesigned</p></html>'}), isA<GoldFormatError>());
  });

  test('telegram preview → newest currency post', () {
    final html = File(_fixture('telegram_sy2naw.html')).readAsStringSync();
    final posts = telegramPreviewPosts(html);
    expect(posts, isNotEmpty);
    final r = pickFx(posts);
    expect(r, isA<FxOk>());
  });

  test('telegram synthetic page order', () {
    String post(String t) => '<div class="tgme_widget_message_text js-message_text" dir="auto">$t</div>';
    final html = post('$fxPostTitle<br/>الدولار الأمريكي: شراء 150 | مبيع 151 (ل.س جديدة)') +
        post('$fxPostTitle<br/>الدولار الأمريكي: شراء 154.25 | مبيع 154.75 (ل.س جديدة)');
    expect(pickFx(telegramPreviewPosts(html)), const FxOk(FxRate(buy: 154.25, sell: 154.75)));
  });

  test('sp-today USD page → buy/sell (new SYP)', () {
    const html = '<div><p class="x">Buy</p><p><span class="a">159.00</span><span>SYP (new)</span></p>'
        '<p>15,900 old</p></div><div><p>Sell</p><p><span>159.75</span><span>SYP (new)</span></p></div>';
    expect(const SpTodayFxParser().parse(html), const FxOk(FxRate(buy: 159.00, sell: 159.75)));
    const faq = 'The current US Dollar (USD) exchange rate in General is 1,590.50 new SYP (159,050 old) for buying and 1,600 new SYP (160,000 old) for selling.';
    expect(const SpTodayFxParser().parse(faq), const FxOk(FxRate(buy: 1590.50, sell: 1600)));
    expect(const SpTodayFxParser().parse('<p>redesigned</p>'), const FxFormatError());
  });

  test('telegram: gold / fuel posts are ignored, USD row is read', () {
    String post(String t) => '<div class="tgme_widget_message_text js-message_text" dir="auto">$t</div>';
    final html = post('الدولار الأمريكي: شراء 150 | مبيع 151') +
        post('سعر غرام الذهب عيار 21<br/>الدولار الأمريكي: شراء 999 | مبيع 999') +
        post('أسعار المحروقات: بنزين 1.2');
    expect(pickFx(telegramPreviewPosts(html)), const FxOk(FxRate(buy: 150, sell: 151)));
  });
}
