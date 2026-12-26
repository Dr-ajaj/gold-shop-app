import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'app_harness.dart';

/// The Saudi web app draws every text with a bundled font; the installed app
/// keeps the phone's own one (the owner compared it with the demo, 2026-12-26).
void main() {
  setUpAll(loadFonts);
  for (final web in [true, false]) {
    testWidgets('web: $web', (t) async {
      AppFonts.browser = web;
      addTearDown(() => AppFonts.browser = false);
      await pumpApp(t, port);
      final families = {for (final e in find.byType(RichText).evaluate()) (e.widget as RichText).text.style?.fontFamily};
      expect(families.contains(null), !web);
    });
  }
}
