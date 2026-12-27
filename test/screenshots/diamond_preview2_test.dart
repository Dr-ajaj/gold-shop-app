/// Pictures of the branches page, the season compass, the feasibility study and
/// the price screen (PREVIEW_DIR), real app on sample data.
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

  for (final (tag, en, size) in [('ar_port', false, port), ('ar_land', false, land), ('ar_pad', false, const Size(1194, 834)), ('en_desk', true, const Size(1440, 900))]) {
    testWidgets(tag, (t) async {
      Terms.dictionary = english;
      AppLanguage.english.value = en;
      addTearDown(() => AppLanguage.english.value = Terms.englishChosen = false);
      final now = DateTime.now();
      final f = FakeBackend(clock: const SystemClock(), shiftDays: DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(2026, 11, 5)).inDays, showcase: true, openTools: true, signedInAs: Role.owner);
      f.openingT.addAll({18: 120, 21: 900, 24: 310});
      f.branches!.limit = 10;
      await pumpApp(t, size, backend: f, branches: true, assets: Platform.environment['ASSETS'] ?? 'shops/dar_dahab');
      Future<void> images() async {
        await t.runAsync(() async {
          for (final e in find.byType(Image).evaluate().toList()) {
            await precacheImage((e.widget as Image).image, e);
          }
        });
        await settle(t);
      }

      await images();
      await t.tap(find.byIcon(Icons.settings_outlined).first);
      await settle(t);
      String say(String ar) => en ? english[ar]! : ar;
      Future<void> group(String g) async {
        final k = find.byKey(ValueKey(size == land ? 'groupPick_$g' : 'group_$g'));
        await t.ensureVisible(k);
        await settle(t);
        await t.tap(k);
        await settle(t);
      }

      Future<void> open(String ar) async {
        final row = find.byKey(ValueKey('row_${say(ar)}'));
        await t.ensureVisible(row);
        await settle(t);
        await t.tap(row);
        await settle(t);
      }

      Future<void> back() async {
        t.state<NavigatorState>(find.byType(Navigator).last).pop();
        await settle(t);
      }

      await group('tools');
      await snap(t, '${tag}_0tools');
      await open('الأفرع');
      await snap(t, '${tag}_1branches');
      if (!en) {
        await t.tap(find.byKey(const ValueKey('branchAdd')));
        await settle(t);
        await t.enterText(find.byKey(const ValueKey('branchName')), 'فرع جدة');
        await settle(t);
        await snap(t, '${tag}_1add');
        await t.tap(find.text('حفظ'));
        await settle(t);
        await t.tap(find.byKey(const ValueKey('branchAdd')));
        await settle(t);
        await t.enterText(find.byKey(const ValueKey('branchName')), 'فرع الدمام');
        await t.tap(find.text('حفظ'));
        await settle(t);
        await snap(t, '${tag}_1four');
      }
      await back();
      for (final (n, r) in [('2panel', 'لوحة المالك'), ('3move', 'نقل بضاعة')]) {
        await open(r);
        await snap(t, '${tag}_$n');
        await back();
      }
      await open('دراسة الجدوى');
      for (final (k, v) in [('studyRent', '9000'), ('studyPay', '8000'), ('studyOther', '1500'), ('studySetup', '60000'), ('studyGrams', '700')]) {
        await t.ensureVisible(find.byKey(ValueKey(k)));
        await t.enterText(find.byKey(ValueKey(k)), v);
      }
      await settle(t);
      FocusManager.instance.primaryFocus?.unfocus();
      await settle(t);
      if (find.byKey(const ValueKey('studyNeed')).evaluate().isNotEmpty) await t.ensureVisible(find.byKey(const ValueKey('studyNeed')));
      await settle(t);
      await snap(t, '${tag}_4study');
      await back();
      await group('app');
      await open('الأسعار');
      await t.ensureVisible(find.byKey(const ValueKey('prBoard')));
      await settle(t);
      await snap(t, '${tag}_5row');
      await t.tap(find.descendant(of: find.byKey(const ValueKey('prBoard')), matching: find.text(say('فتح'))));
      await settle(t);
      await images();
      await snap(t, '${tag}_5screen');
      await t.ensureVisible(find.text(say('العرض على هذا الجهاز')));
      await t.tap(find.text(say('العرض على هذا الجهاز')));
      await settle(t);
      await images();
      await snap(t, '${tag}_5tv');
      await t.tapAt(const Offset(200, 200));
      await settle(t);
      if (tag == 'ar_pad') {
        await t.tap(find.text('ألوان المحل'));
        await settle(t);
        await images();
        await snap(t, '${tag}_5light');
      }
      await back();
      await back();
      await group('diamond');
      await open('بوصلة المواسم');
      await snap(t, '${tag}_6seasons');
      if (size == port) {
        await t.drag(find.byType(Scrollable).last, const Offset(0, -520));
        await settle(t);
        await snap(t, '${tag}_6seasons_b');
      }
    });
  }
}
