import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';

/// Bundle of one shop's app: that shop's folder is all it has.
class _Bundle extends CachingAssetBundle {
  _Bundle(this.dir);
  final String dir;

  @override
  Future<ByteData> load(String key) async {
    if (!key.startsWith('$dir/')) throw FlutterError('Unable to load asset: "$key".');
    return ByteData.sublistView(File(key).readAsBytesSync());
  }
}

void main() {
  List<Directory> folders(String d) => Directory(d).listSync().whereType<Directory>().toList();
  String name(Directory d) => d.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
  Map<String, dynamic> cfg(Directory d) => jsonDecode(File('${d.path}/shop.json').readAsStringSync()) as Map<String, dynamic>;

  test('Saudi shops are in saudi/, the others in shops/, and no id is used twice', () {
    final saudi = folders('saudi'), others = folders('shops');
    for (final d in saudi) {
      expect(cfg(d)['country'], 'SA', reason: d.path);
    }
    for (final d in others) {
      expect(cfg(d)['country'] ?? 'SY', 'SY', reason: d.path);
    }
    final all = [...saudi, ...others];
    for (final d in all) {
      expect(cfg(d)['shop_id'], name(d), reason: d.path);
    }
    expect({for (final d in all) name(d)}.length, all.length);
    expect({for (final d in all) cfg(d)['app_id']}.length, all.length, reason: 'each app installs on its own');
    expect([for (final d in saudi) name(d)], contains('saudi_base'));
    expect([for (final d in others) name(d)], contains('dar_dahab'));
  });

  test('nothing of Dar Dahab in a Saudi folder', () {
    final dar = cfg(Directory('shops/dar_dahab'));
    for (final f in Directory('saudi').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.json'))) {
      final s = f.readAsStringSync();
      for (final w in ['دار دهب', 'dar_dahab', 'dardahab', 'Dar Dahab', dar['supabase_url'] as String, dar['supabase_anon_key'] as String]) {
        expect(s, isNot(contains(w)), reason: f.path);
      }
    }
  });

  test('an app finds its own folder', () async {
    final base = await ShopConfig.load(bundle: _Bundle('saudi/saudi_base'), shopId: 'saudi_base');
    expect(base.isSaudi, isTrue);
    expect(base.logoAsset, 'saudi/saudi_base/logo.png');
    expect(base.logoMaskAsset, 'saudi/saudi_base/logo_mask.png');
    expect(base.hasBackend, isTrue); // its own server since 2026-12-25

    final dar = await ShopConfig.load(bundle: _Bundle('shops/dar_dahab'), shopId: 'dar_dahab');
    expect(dar.isSaudi, isFalse);
    expect(dar.logoAsset, 'shops/dar_dahab/logo.png');
    expect(dar.supabaseUrl, isNot(base.supabaseUrl));
    expect(dar.nameAr, 'دار دهب');

    await expectLater(ShopConfig.load(bundle: _Bundle('shops/dar_dahab'), shopId: 'saudi_base'), throwsFlutterError);
  });
}
