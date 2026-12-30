import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/widgets/lira_text.dart';
import 'package:gold_shop_app/data/models/home_shop.dart' show HomeShop;
import 'package:material_ui/material_ui.dart';

String _plain(List<InlineSpan> s) => TextSpan(children: s).toPlainText().replaceAll(RegExp('[\u2066\u2067\u2069]'), '');

void main() {
  group('«ل.س» small on the left (Saudi base, 2026-12-30)', () {
    tearDown(() => HomeShop.saudi = false);

    test('Dar Dahab: nothing changes', () {
      HomeShop.saudi = false;
      expect(liraLeftSpans('255,827 ل.س', size: 16, symColor: Colors.grey), isNull);
      expect(hasLira('255,827 ل.س'), isFalse);
    });

    test('Saudi base: every amount, sign with the number, «جديدة» with the symbol', () {
      HomeShop.saudi = true;
      expect(_plain(liraLeftSpans('255,827 ل.س', size: 16, symColor: Colors.grey)!), 'ل.س 255,827');
      expect(_plain(liraLeftSpans('-1,200.5 ل.س', size: 16, symColor: Colors.grey)!), 'ل.س -1,200.5');
      expect(_plain(liraLeftSpans('− 300 ل.س', size: 16, symColor: Colors.grey)!), 'ل.س − 300');
      expect(_plain(liraLeftSpans('المتبقي: 15,475 ل.س جديدة · 1 \$', size: 16, symColor: Colors.grey)!), 'المتبقي: ل.س جديدة 15,475 · 1 \$');
      expect(liraLeftSpans('103.00 \$', size: 16, symColor: Colors.grey), isNull);
      final sym = liraLeftSpans('10 ل.س', size: 20, symColor: Colors.grey)!.whereType<TextSpan>().firstWhere((s) => s.text!.contains('ل.س'));
      expect(sym.style!.fontSize, closeTo(20 * liraSymFactor, 1e-9));
    });

    testWidgets('LiraText is the plain Text in Dar Dahab', (t) async {
      HomeShop.saudi = false;
      await t.pumpWidget(const Directionality(textDirection: TextDirection.rtl, child: LiraText('5 ل.س')));
      expect((t.widget(find.byType(Text)) as Text).data, '5 ل.س');
    });
  });
}
