import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/data/contracts.dart';
import 'package:gold_shop_app/features/diamond/show_app.dart';
import 'package:gold_shop_app/features/diamond/show_view.dart';
import 'package:gold_shop_app/features/diamond/showcase_page.dart' show showUrl;
import 'package:gold_shop_app/features/diamond/tv_html.dart';
import 'package:gold_shop_app/features/diamond/tv_view.dart';
import 'package:material_ui/material_ui.dart';

/// The page behind a link: what a stranger sees, and when it is gone.
void main() {
  setUp(() => HomeShop.saudi = Terms.saudi = true);
  tearDown(() => HomeShop.saudi = Terms.saudi = false);

  Map<String, Object?> piece(String name, {num? price = 4777, String? photo}) => {'name': name, 'category': 'rings', 'karat': 21, 'weight': 10, 'price': price, 'photo': photo};
  Map<String, Object?> page({bool album = false, List<Object?>? pieces}) => {'kind': album ? 'album' : 'tv', 'shop': 'محل النور', 'customer': album ? 'أم ريان' : null, 'seconds': 6, 'pieces': pieces ?? [piece('خاتم الندى'), piece('سوار المها')]};

  Future<void> open(WidgetTester t, Future<Map<String, Object?>?> Function() answer, {List<String>? photos, Size size = const Size(1280, 720)}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final shop = await t.runAsync(ShopConfig.load);
    await t.pumpWidget(ShowApp(shop: shop!, token: 'K7M2QX', source: ShowSource(page: (_) => answer(), photo: (n) async { photos?.add(n); throw Exception('offline'); })));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
  }

  test('the address of a link and back', () {
    final tv = ShowLink(id: 'a', kind: ShowKind.tv, token: ShowLink.newToken(ShowKind.tv)), album = ShowLink(id: 'b', kind: ShowKind.album, token: ShowLink.newToken(ShowKind.album));
    expect((tv.token.length, album.token.length), (6, 10));
    for (final l in [tv, album]) {
      expect(l.token, matches(RegExp(r'^[2-9A-HJ-NP-Z]+$')));
      expect(showTokenOf(Uri.parse(showUrl('saudi_base', l))), l.token);
    }
    expect(showUrl('saudi_base', tv), endsWith('/saudibase/app/#/tv/${tv.token}'));
    expect(showTokenOf(Uri.parse('https://x.co/app/#/main')), null);
    expect(showTokenOf(Uri.parse('https://x.co/app/')), null);
  });

  testWidgets('the screen goes from piece to piece, then follows the shop', (t) async {
    var now = page();
    final photos = <String>[];
    await open(t, () async => now, photos: photos);
    expect(find.byType(ShowScreen), findsOneWidget);
    expect(find.text('خاتم الندى'), findsOneWidget);
    expect(find.text('4,777'), findsOneWidget);
    await t.pump(const Duration(seconds: 6));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('سوار المها'), findsOneWidget);
    now = page(pieces: [piece('عقد اللؤلؤ', price: null, photo: 's/p/a.webp')]); // the other two are sold
    await t.pump(ShowApp.every);
    await t.pump(const Duration(seconds: 1));
    expect(find.text('عقد اللؤلؤ'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
    expect(photos, ['s/p/a.webp']);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('an album greets its customer', (t) async {
    await open(t, () async => page(album: true));
    expect(find.byType(AlbumView), findsOneWidget);
    expect(find.text('اخترنا لك يا أم ريان'), findsOneWidget);
    expect(find.text('محل النور'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the price screen shows the shop prices, and says when there is none', (t) async {
    Map<String, Object?> prices(Map<String, Object?> gold, {String design = ''}) => {'kind': 'prices', 'dark': true, 'design': design, 'shop': 'محل النور', 'at': '2026-12-27T09:00:00Z', 'gold': gold};
    await open(t, () async => prices({'24': [524.46, 530.1], '21': [458.9, 463.84]}));
    expect(find.text('524.46'), findsOneWidget);
    expect(find.text('463.84'), findsOneWidget);
    expect(find.text('شراء'), findsOneWidget, reason: 'one table: buy and sell columns');
    expect(find.text('أسعار محل النور اليوم'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await open(t, () async => prices({'21': [458.9, 458.9]}, design: 'made later'));
    expect(find.text('458.90'), findsOneWidget, reason: 'an unknown design shows the first one');
    await t.pumpWidget(const SizedBox());
    await open(t, () async => prices(const {}));
    expect(find.text('لا يوجد سعر بعد'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a Syrian-market shop (v198): lira, the dollar row, the ounce, and no 24-hour karat chart', (t) async {
    await open(t, () async => {
      'kind': 'prices', 'dark': false, 'design': '', 'shop': 'محل النور', 'at': '2026-12-27T09:00:00Z', 'currency': 'SYP',
      'gold': {'21': [16350, 16650], '24': [18580.4, 18920.5]}, 'fx': [110, 112], 'ounce': 4512.3,
      'history': [['2026-12-27T08:00:00Z', 16600], ['2026-12-27T09:00:00Z', 16650]],
    });
    expect(find.text('16,650'), findsOneWidget);
    expect(find.text('18,920.5'), findsOneWidget);
    expect(find.text('الدولار'), findsOneWidget);
    expect(find.text('112'), findsOneWidget);
    expect(find.text('ل.س'), findsNWidgets(6));
    expect(find.text('4512.30 \$'), findsOneWidget, reason: 'no browser here: the ounce is the server\'s');
    expect(find.text('سعر الذهب العالمي مباشر'), findsOneWidget);
    expect(find.byKey(const ValueKey('boardChart')), findsOneWidget);
    expect(find.text('الرسم المباشر يظهر على رابط الشاشة'), findsOneWidget, reason: 'the live chart needs a browser; no drawn stand-in');
    expect(find.text('عيار 21 · آخر 24 ساعة'), findsNothing);
    expect(find.byType(CustomPaint).evaluate().where((e) => (e.widget as CustomPaint).painter != null && '${(e.widget as CustomPaint).painter.runtimeType}'.contains('Chart')), isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a screen standing upright (a phone) gets the board one part under the other, not a small 16:9 in the middle', (t) async {
    Map<String, Object?> board() => {
      'kind': 'prices', 'dark': true, 'design': '', 'shop': 'محل النور', 'at': '2026-12-27T09:00:00Z', 'currency': 'SYP',
      'gold': {'21': [16350, 16650], '24': [18580.4, 18920.5]}, 'fx': [110, 112], 'ounce': 4512.3,
    };
    await open(t, () async => board(), size: const Size(720, 1480));
    expect(find.byKey(const ValueKey('boardTall')), findsOneWidget);
    final chart = t.getRect(find.byKey(const ValueKey('boardChart')));
    const screen = Size(720, 1480);
    expect(chart.width, greaterThan(screen.width * .85), reason: 'the chart is as wide as the screen');
    expect(chart.height, greaterThan(screen.height * .25), reason: 'and takes the lower part of it');
    expect(find.text('4512.30 \$'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await open(t, () async => board());
    expect(find.byKey(const ValueKey('boardTall')), findsNothing, reason: 'a TV lying flat keeps Dar Dahab\'s 16:9 screen');
    await t.pumpWidget(const SizedBox());
  });

  test('the live widgets are Dar Dahab\'s: TradingView gold, its colours, the shop\'s time zone', () {
    final chart = tvChart(dark: true, background: const Color(0xFF1E1613), gold: const Color(0xFFC9A44A), link: const Color(0xFFA8978A), timezone: 'Asia/Damascus');
    expect(chart.scriptSrc, 'https://s3.tradingview.com/external-embedding/embed-widget-advanced-chart.js');
    for (final s in ['"symbol":"TVC:GOLD"', '"interval":"15"', '"timezone":"Asia/Damascus"', '"theme":"dark"', '"backgroundColor":"#1E1613"', '"gridColor":"rgba(201,164,74,0.08)"', '"hide_top_toolbar":true', '"allow_symbol_change":false']) {
      expect(chart.configJson, contains(s));
    }
    expect(chart.linkColor, '#A8978A', reason: 'the «by TradingView» line, as Dar Dahab\'s');
    final light = tvQuote(dark: false);
    expect(light.scriptSrc, endsWith('embed-widget-single-quote.js'));
    expect(light.configJson, contains('"colorTheme":"light"'));
    expect(light.containerStyle, contains('scale(2.6)'));
    expect(light.id, isNot(tvQuote(dark: true).id), reason: 'a new widget when the colours change');
    expect(liveOunceFetch, isNull, reason: 'no spot price asked in tests');
    expect(tvLive, isFalse, reason: 'tests run off the web');
  });

  testWidgets('a deleted link and an empty one say so; no connection waits', (t) async {
    await open(t, () async => null);
    expect(find.text('هذا الرابط لم يعد متاحاً'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await open(t, () async => page(pieces: []));
    expect(find.text('لا توجد قطع معروضة الآن'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    var online = false;
    await open(t, () async => online ? page() : throw PlatformException(code: 'offline'));
    expect(find.byType(ShowScreen), findsNothing);
    online = true;
    await t.pump(const Duration(seconds: 5));
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(ShowScreen), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
