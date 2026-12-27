/// Pictures of «الإعدادات» for the developer who owns the shop (PREVIEW_DIR).
@Tags(['screenshots'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:material_ui/material_ui.dart';

import '../features/saudi/app_harness.dart';

void main() {
  final out = Platform.environment['PREVIEW_DIR'];
  if (out == null) return;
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

  for (final (tag, size) in [('phone', const Size(412, 1520)), ('team', const Size(412, 915)), ('pad', const Size(1194, 834))]) {
    testWidgets(tag, (t) async {
      await pumpApp(t, size, branches: true, assets: Platform.environment['ASSETS'] ?? 'shops/dar_dahab', more: [
        currentUserProvider.overrideWithValue(const AppUser(id: 'u-both', email: 'owner@demo.local', role: Role.owner, isDeveloper: true)),
        supportNumbersVisibleProvider.overrideWith((ref) => Stream.value(true)),
      ]);
      await t.tap(find.byIcon(Icons.settings_outlined).first);
      await settle(t);
      final wide = find.byKey(const ValueKey('groupPick_tools')).evaluate().isNotEmpty;
      final key = ValueKey('${wide ? 'groupPick' : 'group'}_${tag == 'team' ? 'team' : 'tools'}');
      await t.ensureVisible(find.byKey(key));
      await settle(t);
      await t.tap(find.byKey(key));
      await settle(t);
      await t.runAsync(() async {
        for (final e in find.byType(Image).evaluate().toList()) {
          await precacheImage((e.widget as Image).image, e);
        }
      });
      await settle(t);
      final box = t.renderObject<RenderRepaintBoundary>(find.byKey(shot));
      await t.runAsync(() async {
        final img = await box.toImage(pixelRatio: 2);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$out/$tag.png')..createSync(recursive: true)..writeAsBytesSync(ByteData.sublistView(png!).buffer.asUint8List());
      });
    });
  }
}
