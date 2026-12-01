import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/features/sales/widgets/day_picker_dialog.dart';
import 'package:material_ui/material_ui.dart';

final _shop = ShopConfig.fromJson('dar_dahab', const {'name_ar': 'دار دهب'});

Widget _host(void Function(BuildContext) onTap) => MaterialApp(
  theme: buildTheme(_shop.colors),
  locale: const Locale('ar'),
  supportedLocales: const [Locale('ar')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: Directionality(
    textDirection: TextDirection.rtl,
    child: Builder(
      builder: (context) => Scaffold(
        body: Center(child: TextButton(onPressed: () => onTap(context), child: const Text('open'))),
      ),
    ),
  ),
);

Iterable<SalesRingPainter> _rings(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((p) => p.foregroundPainter)
    .whereType<SalesRingPainter>();

void main() {
  test('ring sweep has a 60° floor and opacity follows the ratio', () {
    const low = SalesRingPainter(color: Colors.amber, ratio: 0.1);
    const full = SalesRingPainter(color: Colors.amber, ratio: 1);
    expect(low.sweep, closeTo(math.pi / 3, 1e-9));
    expect(full.sweep, closeTo(2 * math.pi, 1e-9));
    expect(low.opacity, closeTo(0.325, 1e-9));
    expect(full.opacity, 1.0);
  });

  testWidgets('rings only on days with sales; loads other months; OK returns the day', (tester) async {
    DateTime? result;
    final loaded = <String>[];
    await tester.pumpWidget(
      _host((context) async {
        result = await showDayPicker(
          context: context,
          initialDate: DateTime(2026, 11, 15),
          firstDate: DateTime(2020),
          lastDate: DateTime(2026, 11, 20),
          dayCounts: const {'2026-11-03': 1, '2026-11-10': 4},
          loadMonthCounts: (ym) async {
            loaded.add(ym);
            return {'$ym-05': 2};
          },
        );
      }),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final rings = _rings(tester).toList();
    expect(rings, hasLength(2));
    expect(rings.map((r) => r.ratio), containsAll(<double>[0.25, 1.0]));
    final l = MaterialLocalizations.of(tester.element(find.byType(CalendarDatePicker)));
    expect(find.text(l.cancelButtonLabel), findsOneWidget);

    // Previous month → its counts are loaded and drawn.
    await tester.tap(find.byTooltip(l.previousMonthTooltip));
    await tester.pumpAndSettle();
    expect(loaded, ['2026-10']);
    expect(_rings(tester).map((r) => r.ratio), contains(1.0));

    await tester.tap(find.byTooltip(l.nextMonthTooltip));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.formatDecimal(3)).first);
    await tester.pump();
    await tester.tap(find.text(l.okButtonLabel));
    await tester.pumpAndSettle();
    expect(result, DateTime(2026, 11, 3));
  });

  testWidgets('without counts no rings are drawn', (tester) async {
    await tester.pumpWidget(
      _host((context) {
        showDayPicker(
          context: context,
          initialDate: DateTime(2026, 11, 15),
          firstDate: DateTime(2020),
          lastDate: DateTime(2026, 11, 20),
        );
      }),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(_rings(tester), isEmpty);
    expect(find.byType(CalendarDatePicker), findsOneWidget);
  });
}
