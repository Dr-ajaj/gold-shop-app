/// Pictures of the diamond package's tools (PREVIEW_DIR), real app on sample data.
@Tags(['screenshots'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/l10n/en.dart';
import 'package:material_ui/material_ui.dart';

import '../features/saudi/app_harness.dart';

void main() {
  final out = Platform.environment['PREVIEW_DIR'];
  setUpAll(() async {
    await loadFonts();
    // The names a test falls back to for the phone's own font.
    for (final fam in ['sans-serif', 'system-ui', '.AppleSystemUIFont', 'Segoe UI', 'Arial', 'Ubuntu', 'Cantarell', 'Noto Sans', 'Noto Sans Arabic']) {
      final l = FontLoader(fam);
      for (final w in ['Regular', 'Medium', 'Bold']) {
        l.addFont(File('assets/fonts/IBMPlexSansArabic-$w.ttf').readAsBytes().then(ByteData.sublistView));
      }
      await l.load();
    }
  });
  Future<void> snap(WidgetTester t, String name) async {
    final box = t.renderObject<RenderRepaintBoundary>(find.byKey(shot));
    await t.runAsync(() async {
      final img = await box.toImage(pixelRatio: 2);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File('$out/$name.png')..createSync(recursive: true)..writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  for (final (tag, en, size) in [('ar_port', false, port), ('ar_land', false, land), ('en_port', true, port)]) {
    testWidgets(tag, (t) async {
      Terms.dictionary = english;
      AppLanguage.english.value = en;
      addTearDown(() => AppLanguage.english.value = Terms.englishChosen = false);
      final now = DateTime.now();
      final f = FakeBackend(clock: const SystemClock(), shiftDays: DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(2026, 11, 5)).inDays, showcase: true, openTools: true, signedInAs: Role.owner);
      f.openingT.addAll({18: 620, 21: 2450, 24: 310});
      await pumpApp(t, size, backend: f, assets: Platform.environment['ASSETS'] ?? 'shops/dar_dahab');
      await t.runAsync(() async {
        for (final e in find.byType(Image).evaluate()) {
          await precacheImage((e.widget as Image).image, e);
        }
      });
      f.snapshotsT.add(PriceSnapshot(id: 'y', takenAt: now.subtract(const Duration(days: 1)), source: PriceSourceKind.world, gold: {for (final e in f.snapshotsT.first.gold.entries) e.key: KaratPrice(usdBuy: e.value.usdBuy * .9925, usdSell: e.value.usdSell * .9925)}));
      f.changed();
      await t.tap(find.byIcon(Icons.settings_outlined).first);
      await settle(t);
      await t.tap(find.byKey(ValueKey(size == land ? 'groupPick_diamond' : 'group_diamond')));
      await settle(t);
      await snap(t, '${tag}_1settings');
      for (final (n, r) in [('2wealth', 'ميزان الثروة'), ('3shield', 'الدرع الذهبي')]) {
        await t.tap(find.byKey(ValueKey('row_${en ? english[r]! : r}')));
        await settle(t);
        await snap(t, '${tag}_$n');
        t.state<NavigatorState>(find.byType(Navigator).last).pop();
        await settle(t);
      }
    }, skip: out == null);
  }
}
