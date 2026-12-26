import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/shop_identity.dart';

void main() {
  String read(String p) => File(p).readAsStringSync();
  ShopIdentity of(String shop, Map<String, dynamic> j) => ShopIdentity.fromJson(shop, j);

  test('dar_dahab: the committed files are already its identity', () {
    final id = of('dar_dahab', jsonDecode(read('shops/dar_dahab/shop.json')) as Map<String, dynamic>);
    for (final (path, f) in [('pubspec.yaml', id.pubspec), ('web/manifest.json', id.manifest), ('web/index.html', id.indexHtml)]) {
      expect(f(read(path)), read(path), reason: path);
    }
    expect(id.xcconfig, read('ios/Flutter/Shop.xcconfig'));
    for (final n in webIcons) {
      expect(File('shops/dar_dahab/web/$n').readAsBytesSync(), File(n == 'favicon.png' ? 'web/$n' : 'web/icons/$n').readAsBytesSync(), reason: n);
    }
  });

  test('another shop: nothing of the first one is left', () {
    final id = of('my_shop', {'name_ar': 'مجوهرات "س" & أبناؤه', 'colors': {'bg': '#102030'}, 'icon_bg': '#445566'});
    final pub = id.pubspec(read('pubspec.yaml')), man = id.manifest(read('web/manifest.json')), html = id.indexHtml(read('web/index.html'));
    for (final s in [pub, man, html, id.xcconfig]) {
      expect(s, isNot(anyOf(contains('dar_dahab/'), contains('دار دهب'), contains('F7F3ED'))));
    }
    expect('- shops/'.allMatches(pub).length, 1);
    expect(pub, contains('adaptive_icon_background: "#445566"'));
    expect((jsonDecode(man) as Map)['short_name'], 'مجوهرات "س" & أبناؤه');
    expect(html, contains('<title>مجوهرات &quot;س&quot; &amp; أبناؤه</title>'));
    expect(id.appId, 'app.goldshop.myshop');
    // And back again.
    final dar = of('dar_dahab', jsonDecode(read('shops/dar_dahab/shop.json')) as Map<String, dynamic>);
    expect(dar.pubspec(pub), read('pubspec.yaml'));
    expect(dar.manifest(man), read('web/manifest.json'));
    expect(dar.indexHtml(html), read('web/index.html'));
  });

  test('the Saudi base: its own folder, and back to dar_dahab', () {
    expect(shopDir('dar_dahab'), 'shops/dar_dahab');
    final dir = shopDir('saudi_base');
    expect(dir, 'saudi/saudi_base');
    final id = ShopIdentity.fromJson('saudi_base', jsonDecode(read('$dir/shop.json')) as Map<String, dynamic>, dir: dir);
    final pub = id.pubspec(read('pubspec.yaml'));
    expect(pub, allOf(contains('    - saudi/saudi_base/\n'), isNot(contains('dar_dahab'))));
    expect('saudi/saudi_base/app_icon'.allMatches(pub).length, 3);
    for (final f in ['app_icon.png', 'app_icon_foreground.png', 'logo.png', 'logo_mask.png', for (final n in webIcons) 'web/$n']) {
      expect(File('$dir/$f').existsSync(), isTrue, reason: f);
    }
    final html = id.indexHtml(read('web/index.html'));
    expect(html, contains('src="assets/saudi/saudi_base/logo.png"'), reason: 'its logo while the app loads');
    expect(html, contains('<meta name="text-scale" content="scale">'));
    expect(id.indexHtml(html), html);
    final dar = of('dar_dahab', jsonDecode(read('shops/dar_dahab/shop.json')) as Map<String, dynamic>);
    expect(dar.pubspec(pub), read('pubspec.yaml'));
    expect(dar.indexHtml(html), read('web/index.html'), reason: 'no splash of another shop');
  });

  test('a file that changed shape fails instead of keeping the old name', () {
    expect(() => of('x', {'name_ar': 'س'}).indexHtml('<html></html>'), throwsStateError);
  });
}
