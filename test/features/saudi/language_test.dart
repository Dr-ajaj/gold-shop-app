import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/app/app.dart';
import 'package:gold_shop_app/app/side_rail.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart' show MemoryStore;
import 'package:gold_shop_app/features/export/file_delivery.dart';
import 'package:gold_shop_app/features/export/invoice_image.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';
import 'package:gold_shop_app/l10n/en.dart';
import 'package:material_ui/material_ui.dart';

import 'app_harness.dart';

final _arabic = RegExp('[\u0600-\u06FF]');

/// Every text on the screen that still has Arabic in it.
Set<String> arabicOnScreen(WidgetTester t) => {
  for (final p in t.allRenderObjects.whereType<RenderParagraph>())
    if (_arabic.hasMatch(p.text.toPlainText())) p.text.toPlainText(),
  for (final f in t.widgetList<InputDecorator>(find.byType(InputDecorator)))
    for (final s in [f.decoration.labelText, f.decoration.hintText])
      if (s != null && _arabic.hasMatch(s)) s,
};

class _Files implements FileDelivery {
  final made = <Uint8List>[];
  @override
  dynamic noSuchMethod(Invocation i) {
    made.add(i.namedArguments[#bytes] as Uint8List);
    return Future.value(const DeliveryResult(message: 'الملف جاهز ✓'));
  }
}

Future<ProviderContainer> pumpEnglish(WidgetTester t, Size size) async {
  Terms.dictionary = english;
  await AppLanguage.choose(toEnglish: true);
  addTearDown(() {
    AppLanguage.english.value = false;
    Terms.englishChosen = false;
  });
  return pumpApp(t, size);
}

/// What the sample shop typed itself: names, pieces, notes. It stays as typed.
const _typed = [
  'المحل الأول', 'أبو أحمد', 'أبو فهد', 'أم عبدالله', 'أحمد', 'سعد', 'رامي', 'هبة', 'أبو سلطان', 'أم ريان', 'أبو تركي', 'نورة السالم', 'سالم', 'ماجد', 'ورشة الرياض', 'ورشة جدة', //
  'سلسلة باسم "سارة"', 'خاتم خطوبة بحجر', 'أسورة مبرومة', 'القفل مكسور', 'تصغير قياس', 'حلق', 'لحام', 'ضيافة', 'صيانة الميزان', 'فاتورة أكتوبر',
  'سبيكة 10 جرامات', 'طقم عروس', 'تعليقة قطرة', 'سلسلة رفيعة', 'عقد كلاسيكي', 'قرط متدلٍّ', 'قرط دائري', 'محبس محفور', 'محبس سادة', 'خاتم ناعم', 'خاتم مشغول', 'سوار بفصوص', 'سوار مبروم', //
  'طقم', 'خاتم', 'أسورة', 'تعليقة', 'عقد', 'العربية', 'أ', 'س', 'ر', 'ه', 'ن',
];

/// [found] without what the shop typed.
Iterable<String> _left(Set<String> found) => found.where((s) {
  for (final t in _typed) {
    s = t.length == 1 ? (s == t ? '' : s) : s.replaceAll(t, '');
  }
  return _arabic.hasMatch(s);
});

void main() {
  setUpAll(loadFonts);

  testWidgets('English: no Arabic text of the app is left on any page', (t) async {
    await pumpEnglish(t, const Size(500, 2400));
    void check(String at) => expect(_left(arabicOnScreen(t)), isEmpty, reason: at);
    check('home');
    for (final (n, i) in [('reports', Icons.bar_chart_outlined), ('customers', Icons.people_outline), ('workshop', Icons.handyman_outlined), ('settings', Icons.settings_outlined)]) {
      await t.tap(find.byIcon(i).first);
      await settle(t);
      check(n);
      for (final s in n == 'workshop' ? const ['Custom orders', 'Repairs'] : const <String>[]) {
        await t.tap(find.text(s).first);
        await settle(t);
        check('$n $s');
      }
    }
    for (final g in ['tools', 'diamond', 'team', 'app']) {
      await t.tap(find.byKey(ValueKey('group_$g')));
      await settle(t);
    }
    check('settings');
    // The activity log shows the sample shop's own lines, so it is not here.
    for (final r in ['Stock', 'Display pieces', 'Expenses', 'Daily cash closing', 'Gold zakat calculator', 'Wealth scale', 'Golden shield', 'Expert eye', 'Opportunity hunter', 'VIP customers', 'Security', 'Staff', 'Devices', 'Message support', 'Prices', 'Server storage', 'About the app', 'Currency', 'Language']) {
      final row = find.byKey(ValueKey('row_$r'));
      await t.ensureVisible(row);
      await t.tap(row);
      await settle(t);
      check(r);
      t.state<NavigatorState>(find.byType(Navigator).last).pop();
      await settle(t);
    }
  });

  testWidgets('choosing English turns the open app, and Arabic turns it back', (t) async {
    Terms.dictionary = english;
    addTearDown(() => AppLanguage.english.value = Terms.englishChosen = false);
    final c = await pumpApp(t, land);
    c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
    await settle(t);
    await t.enterText(find.byType(TextField).at(1), '7.25');
    await AppLanguage.choose(toEnglish: true);
    await settle(t);
    expect(find.text("Today's prices"), findsOneWidget);
    expect(find.text('أسعار اليوم'), findsNothing);
    expect(find.widgetWithText(TextField, '7.25'), findsWidgets);
    // English reads from the left, so the bar moves there.
    expect(t.getRect(find.byType(SideRail)).left, 0);

    await t.tap(find.byIcon(Icons.settings_outlined));
    await settle(t);
    await t.ensureVisible(find.byKey(const ValueKey('groupPick_app')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('groupPick_app')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('row_Language')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('language_ar')));
    await settle(t);
    expect(find.text('الإعدادات'), findsWidgets);
    expect(find.text('Settings'), findsNothing);
    expect(t.getRect(find.byType(SideRail)).right, land.width);
  });

  testWidgets('the invoice is the same Arabic one in both languages', (t) async {
    Terms.dictionary = english;
    addTearDown(() => AppLanguage.english.value = Terms.englishChosen = false);
    final files = _Files();
    final c = await pumpApp(t, port, more: [fileDeliveryProvider.overrideWithValue(files)]);
    final sale = (await t.runAsync(() => c.read(salesRepoProvider).watchSales().first))!.first;
    for (final en in [false, true]) {
      await AppLanguage.choose(toEnglish: en);
      await settle(t);
      expect(Terms.english, en);
      await t.runAsync(() => shareSaleInvoice(t.element(find.byType(GoldShopApp)) as WidgetRef, sale));
    }
    expect(files.made.first.length, greaterThan(1000));
    expect(files.made.last, files.made.first);
  });

  testWidgets('an employee with no settings still has the language', (t) async {
    await pumpApp(t, port, backend: FakeBackend(clock: const SystemClock(), openTools: true, signedInAs: Role.sales));
    await t.tap(find.byIcon(Icons.settings_outlined).first);
    await settle(t);
    expect(find.byKey(const ValueKey('row_اللغة')), findsOneWidget);
    expect(find.byKey(const ValueKey('row_المخزون')), findsNothing);
  });

  testWidgets('the switch closed: Arabic, without the row', (t) async {
    final f = FakeBackend(clock: const SystemClock(), openTools: true, signedInAs: Role.owner);
    Terms.dictionary = english;
    AppLanguage.english.value = true;
    addTearDown(() => AppLanguage.english.value = Terms.englishChosen = false);
    await pumpApp(t, port, backend: f);
    expect(find.text("Today's prices"), findsOneWidget);
    f.features.apply({'open': <String>[], 'known': [Features.language]}, now: DateTime.now());
    await settle(t);
    expect(find.text('أسعار اليوم'), findsOneWidget);
    await t.tap(find.byIcon(Icons.settings_outlined).first);
    await settle(t);
    await t.tap(find.byKey(const ValueKey('group_app')));
    await settle(t);
    expect(find.byKey(const ValueKey('row_اللغة')), findsNothing);
  });

  testWidgets('Dar Dahab: no language, and English never shows', (t) async {
    Terms.dictionary = english;
    AppLanguage.english.value = true;
    addTearDown(() => AppLanguage.english.value = Terms.englishChosen = false);
    await pumpApp(t, port, saudi: false);
    expect(find.text('أسعار اليوم'), findsOneWidget);
    await t.tap(find.byIcon(Icons.settings_outlined).first);
    await settle(t);
    await t.tap(find.byKey(const ValueKey('group_app')));
    await settle(t);
    expect(find.byKey(const ValueKey('row_اللغة')), findsNothing);
  });

  test('the choice stays on the device', () async {
    final store = MemoryStore();
    addTearDown(() => AppLanguage.english.value = false);
    await AppLanguage.load(store);
    expect(AppLanguage.english.value, isFalse);
    await AppLanguage.choose(toEnglish: true);
    AppLanguage.english.value = false;
    await AppLanguage.load(store);
    expect(AppLanguage.english.value, isTrue);
  });
}
