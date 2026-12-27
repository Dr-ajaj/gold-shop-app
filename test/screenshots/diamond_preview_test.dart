/// Pictures of the diamond package's tools (PREVIEW_DIR), real app on sample data.
@Tags(['screenshots'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/diamond/show_view.dart' show AlbumView;
import 'package:gold_shop_app/features/pieces/piece_labels.dart' show LabelSize;
import 'package:gold_shop_app/features/settings/widgets/kit.dart' show Seg;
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

  Future<void> photos(WidgetTester t) async {
    await t.runAsync(() async {
      for (final e in find.byType(Image).evaluate().toList()) {
        await precacheImage((e.widget as Image).image, e);
      }
    });
    await settle(t);
  }

  for (final (tag, en, size) in [('ar_port', false, port), ('ar_land', false, land), ('en_port', true, port), ('ar_pad', false, const Size(1194, 834)), ('ar_desk', false, const Size(1440, 900)), ('en_desk', true, const Size(1440, 900))]) {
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
      final at = f.snapshotsT.first.gold;
      f.diamond.targetsT
        ..clear()
        ..['a'] = PriceTarget(id: 'a', karat: 21, down: true, usd: at[21]!.usdSell - 9 / 3.75, createdAt: now.subtract(const Duration(days: 2)))
        ..['b'] = PriceTarget(id: 'b', karat: 24, down: false, usd: at[24]!.usdSell + 22 / 3.75, createdAt: now.subtract(const Duration(days: 3)))
        ..['c'] = PriceTarget(id: 'c', karat: 21, down: false, usd: at[21]!.usdSell - 4 / 3.75, createdAt: now.subtract(const Duration(days: 9)), hitAt: DateTime(now.year, now.month, now.day - 1, 16, 20));
      f.changed();
      await t.tap(find.byIcon(Icons.settings_outlined).first);
      await settle(t);
      await t.ensureVisible(find.byKey(ValueKey(size == land ? 'groupPick_diamond' : 'group_diamond')));
      await t.tap(find.byKey(ValueKey(size == land ? 'groupPick_diamond' : 'group_diamond')));
      await settle(t);
      await snap(t, '${tag}_1settings');
      for (final (n, r) in [('2wealth', 'ميزان الثروة'), ('3shield', 'الدرع الذهبي'), ('4expert', 'القطع الراكدة'), ('5hunter', 'تنبيه السعر'), ('6vip', 'كبار العملاء'), ('7show', 'المعرض الحي'), ('8album', 'الألبوم الخاص')]) {
        final row = find.byKey(ValueKey('row_${en ? english[r]! : r}'));
        await t.ensureVisible(row);
        await settle(t);
        await t.tap(row);
        await settle(t);
        if (n == '7show') await photos(t);
        await snap(t, '${tag}_$n');
        if (n == '7show' && size != port) {
          await t.ensureVisible(find.text(en ? english['العرض على هذا الجهاز']! : 'العرض على هذا الجهاز'));
          await t.tap(find.text(en ? english['العرض على هذا الجهاز']! : 'العرض على هذا الجهاز'));
          await settle(t);
          await photos(t);
          await snap(t, '${tag}_7tv');
          await t.tapAt(const Offset(200, 200));
          await settle(t);
        }
        if (n == '8album') {
          await t.ensureVisible(find.byKey(const ValueKey('album_s1')));
          await t.tap(find.byKey(const ValueKey('album_s1')));
          await settle(t);
          await photos(t);
          await snap(t, '${tag}_8edit');
          await t.ensureVisible(find.byKey(const ValueKey('albumLook')));
          await t.tap(find.byKey(const ValueKey('albumLook')));
          await settle(t);
          await photos(t);
          await snap(t, '${tag}_8look');
          Navigator.of(t.element(find.byType(AlbumView))).pop();
          await settle(t);
          Navigator.of(t.element(find.byKey(const ValueKey('albumLook')))).pop();
          await settle(t);
        }
        final open = {'5hunter': 'سعر جديد أنتظره', '6vip': 'إضافة'}[n];
        if (open != null && !en) {
          await t.tap(find.text(open));
          await settle(t);
          if (n == '5hunter') await t.enterText(find.byKey(const ValueKey('targetPrice')), '445');
          if (n == '6vip') await t.enterText(find.byKey(const ValueKey('customerField')), 'أبو');
          await settle(t);
          await snap(t, '${tag}_${n}_form');
          Navigator.of(t.element(find.text('حفظ').last)).pop();
          await settle(t);
        }
        t.state<NavigatorState>(find.byType(Navigator).last).pop();
        await settle(t);
      }
      final pieces = find.byKey(ValueKey('row_${en ? english['المعروضات']! : 'المعروضات'}'));
      final tools = find.byKey(ValueKey(size == land ? 'groupPick_tools' : 'group_tools'));
      await t.ensureVisible(tools);
      await settle(t);
      await t.tap(tools);
      await settle(t);
      await t.ensureVisible(pieces);
      await t.tap(pieces);
      await settle(t);
      await photos(t);
      await snap(t, '${tag}_9pieces');
      await t.tap(find.byKey(const ValueKey('pieceLabels')));
      await settle(t);
      for (final p in ['piece9', 'piece12']) {
        await t.ensureVisible(find.byKey(ValueKey('choose_$p')));
        await settle(t);
        await t.tap(find.byKey(ValueKey('choose_$p')), warnIfMissed: false);
      }
      await settle(t);
      if (find.byType(Seg<LabelSize>).evaluate().isNotEmpty) await t.ensureVisible(find.byType(Seg<LabelSize>));
      await settle(t);
      await photos(t);
      await snap(t, '${tag}_9labels');
    }, skip: out == null);
  }
}
