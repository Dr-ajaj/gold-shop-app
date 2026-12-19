import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/data/data.dart';

void main() {
  test('Dar Dahab shop.json lists its screen themes', () {
    final j = (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>();
    final c = ShopConfig.fromJson('dar_dahab', j);
    expect(c.screenThemes, [('dark', 'الغامق'), ('dardahab', 'دار دهب')]);
  });

  test('screen_theme is saved with the shop settings and survives a round trip', () {
    const s = ShopSettings();
    expect(s.screenTheme, isNull);
    final t = s.withScreenTheme('dardahab');
    expect(t.toKv()['screen_theme'], 'dardahab');
    expect(ShopSettings.fromKv(t.toKv()).screenTheme, 'dardahab');
  });
}
