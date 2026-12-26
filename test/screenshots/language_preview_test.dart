@Tags(['screenshots'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';
import 'package:gold_shop_app/l10n/en.dart';
import 'package:material_ui/material_ui.dart';

import '../features/saudi/app_harness.dart';

/// Pictures of the Saudi app sideways and in English (PREVIEW_DIR), taken in a
/// copy where `dart tool/shop_identity.dart saudi_base` was run (ASSETS).
void main() {
  final out = Platform.environment['PREVIEW_DIR'], assets = Platform.environment['ASSETS'] ?? 'saudi/saudi_base';
  setUpAll(loadFonts);

  Future<void> snap(WidgetTester t, String name) async {
    final box = t.renderObject<RenderRepaintBoundary>(find.byKey(shot));
    await t.runAsync(() async {
      for (final e in find.byType(Image).evaluate()) {
        await precacheImage((e.widget as Image).image, e);
      }
    });
    await t.pump(const Duration(milliseconds: 300));
    await t.runAsync(() async {
      final img = await box.toImage(pixelRatio: 2);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File('$out/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  for (final (en, tag) in [(true, 'en'), (false, 'ar')]) {
    for (final (size, form) in [(land, 'land'), (port, 'port')]) {
      testWidgets('$tag $form', (t) async {
        Terms.dictionary = english;
        AppLanguage.english.value = en;
        addTearDown(() => AppLanguage.english.value = Terms.englishChosen = false);
        final c = await pumpApp(t, size, assets: assets);
        await snap(t, '${tag}_${form}_1home');
        for (final (n, i) in [('2reports', Icons.bar_chart_outlined), ('3customers', Icons.people_outline), ('4workshop', Icons.handyman_outlined), ('5settings', Icons.settings_outlined)]) {
          await t.tap(find.byIcon(i).first);
          await settle(t);
          await snap(t, '${tag}_${form}_$n');
        }
        if (form == 'port') {
          for (final g in ['app', 'team', 'tools']) {
            await t.tap(find.byKey(ValueKey('group_$g')));
            await settle(t);
          }
          await snap(t, '${tag}_${form}_6open');
          for (final r in ['المخزون', 'المصروفات', 'إغلاق الصندوق اليومي', 'الموظفون', 'سجل النشاط', 'الأسعار', 'اللغة']) {
            final row = find.byKey(ValueKey('row_${en ? tr(r) : r}'));
            await t.ensureVisible(row);
            await t.tap(row);
            await settle(t);
            await snap(t, '${tag}_${form}_7${english[r]!.split(' ').first}');
            t.state<NavigatorState>(find.byType(Navigator).last).pop();
            await settle(t);
          }
        }
        await t.tap(find.byIcon(Icons.home_outlined).first);
        await settle(t);
        c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
        await settle(t);
        await snap(t, '${tag}_${form}_8sale');
      }, skip: out == null);
    }
  }
}
