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
}
