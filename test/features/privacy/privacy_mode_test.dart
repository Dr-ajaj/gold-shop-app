/// «وضع الخصوصية»: the developer account sees ★★★ instead of business
/// numbers until the shop owner allows tech support (`support_numbers_visible`);
/// owners and staff are never affected; only the owner can switch it.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/app/app.dart';
import 'package:gold_shop_app/app/router.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/header_chips.dart' as hdr;
import 'package:gold_shop_app/core/widgets/number_mask.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/sync/support_access_store.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart' show MemoryStore;
import 'package:gold_shop_app/features/reports/month_chart.dart';
import 'package:gold_shop_app/features/sales/widgets/day_picker_dialog.dart';
import 'package:gold_shop_app/features/sales/widgets/ui.dart' show pickDay;
import 'package:gold_shop_app/features/settings/data/app_lock.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/data/update_service.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:gold_shop_app/features/settings/settings_screen.dart';
import 'package:material_ui/material_ui.dart';

final _shop = ShopConfig.fromJson('dar_dahab', (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>());

class _NoBiometric implements BiometricAuth {
  @override
  Future<Set<BiometricKind>> available() async => {};
  @override
  Future<bool> authenticate(String reasonAr) async => false;
}

/// The developer holding an owner row (sees every screen of the shop).
const _devMember = AuthState(AuthStatus.signedIn, user: AppUser(id: 'u-dev', email: 'dev@dardahab.local', role: Role.owner, isDeveloper: true, memberId: 'm0'));

FakeBackend _asDeveloper() => FakeBackend()..auth.publish(_devMember);

Future<void> _pumpApp(WidgetTester t, FakeBackend f, {Size size = const Size(430, 2400)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(ProviderScope(
    overrides: [
      shopConfigProvider.overrideWithValue(_shop),
      lockStoreProvider.overrideWithValue(InMemoryLockStore()),
      biometricProvider.overrideWithValue(_NoBiometric()),
      dataBackendProvider.overrideWithValue(DataBackend.fake(f)),
      updateCheckerProvider.overrideWithValue(UpdateChecker(platformKey: 'android', fetch: (_) async => throw const SocketException('offline'))),
      hdr.freeExpiryProvider.overrideWith((ref) async => null),
    ],
    child: GoldShopApp(router: buildRouter(auth: f.auth)),
  ));
  await t.pump();
  await t.pump(const Duration(milliseconds: 100));
  await t.pump(const Duration(milliseconds: 400));
}

Future<void> _tab(WidgetTester t, String label) async {
  await t.tap(find.text(label).last);
  await t.pump();
  await t.pump(const Duration(milliseconds: 600));
}

/// Every piece of text on screen (onstage).
List<String> _texts(WidgetTester t) => [for (final w in t.widgetList<RichText>(find.byType(RichText))) w.text.toPlainText()];

/// Money / weights / prices («535.00», «0.5316», «1,547,500»); dates, times,
/// karats and versions never look like this.
final _num = RegExp(r'\d\.\d{2}|\d,\d{3}');

/// Business counts («4 عملية», «3 موظفين», «2 ×»).
final _count = RegExp(r'\d+\s*(عملية|شراء|بيع|موظفين|×)');

/// The fee field's placeholder «0.085» is an example, not shop data.
List<String> _leaks(WidgetTester t) => _texts(t).where((s) => s != '0.085' && (_num.hasMatch(s) || _count.hasMatch(s))).toList();
/// The app has three PillButton widgets (core, sales, settings kit).
Finder _pill(String label) => find.ancestor(of: find.text(label), matching: find.byWidgetPredicate((w) => w.runtimeType.toString() == 'PillButton')).first;
Object? _onPressed(WidgetTester t, Finder f) => (t.widget(f) as dynamic).onPressed;

int _stars(WidgetTester t) => _texts(t).where((s) => s.contains(NumMask.text)).length;

void main() {
  tearDown(() => NumMask.on = false);

  group('formatters', () {
    test('every display formatter answers ★★★ while on; raw() and off are untouched', () {
      expect(f2(535), '535.00');
      NumMask.on = true;
      for (final s in [f2(535), f4(0.5316), fw(4.31), fInt(1500), sg(0.1), fmtL(15475), fmtOldL(154.75), fCount(12), weightWords(4.31), numWords(12)]) {
        expect(s, NumMask.text);
      }
      expect(liraText(154.75, LiraMode.both), isNot(contains(RegExp(r'\d'))));
      expect(paymentsText(const [PaymentLine(method: PayMethod.cash, currency: Currency.usd, amount: 100)], 150, LiraMode.both, withTotal: true), isNot(contains(RegExp(r'\d'))));
      expect(NumMask.raw(() => f2(535)), '535.00');
      expect(NumMask.on, isTrue);
      expect(maskDigits('شراء: 5.20 غ عيار 21 · 110.50 \$/غ'), 'شراء: ★★★ غ عيار 21 · ★★★ \$/غ');
      NumMask.on = false;
      expect(f4(0.5316), '0.5316');
      expect(maskDigits('5.20 غ'), '5.20 غ');
    });
  });

  group('numbersMaskedProvider', () {
    Future<bool> masked(FakeBackend f) async {
      final c = ProviderContainer(overrides: [dataBackendProvider.overrideWithValue(DataBackend.fake(f))]);
      addTearDown(c.dispose);
      c.listen(numbersMaskedProvider, (_, _) {});
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      return c.read(numbersMaskedProvider);
    }

    test('developer masked by default; owner / staff never; unmasked once allowed', () async {
      expect(await masked(_asDeveloper()), isTrue);
      expect(await masked(FakeBackend()..auth.signInAsDeveloper()), isTrue);
      for (final r in Role.values) {
        expect(await masked(FakeBackend(signedInAs: r)), isFalse, reason: '$r');
      }
      final allowed = _asDeveloper();
      await allowed.supportAccess.set(true);
      expect(await masked(allowed), isFalse);
    });

    test('AccessStatus reads support_numbers_visible (default false)', () {
      expect(AccessStatus.fromJson(const {'developer': true}).supportNumbersVisible, isFalse);
      expect(AccessStatus.fromJson(const {'developer': true, 'support_numbers_visible': true}).supportNumbersVisible, isTrue);
    });

    test('the device keeps the last answer (offline)', () async {
      final store = MemoryStore();
      await (SupportAccessStore(store)).set(true);
      final again = SupportAccessStore(store);
      expect(again.visible, isFalse);
      await again.load();
      expect(again.visible, isTrue);
    });
  });

  group('only the owner switches it', () {
    test('developer refused, developer with an owner row refused, manager / staff refused, owner ok', () async {
      final dev = FakeBackend()..auth.signInAsDeveloper();
      await expectLater(dev.support.setVisible(true), throwsA(DataException.permission));
      final devOwner = _asDeveloper();
      await expectLater(devOwner.support.setVisible(true), throwsA(DataException.permission));
      for (final r in [Role.manager, Role.sales, Role.viewer]) {
        final f = FakeBackend(signedInAs: r);
        await expectLater(f.support.setVisible(true), throwsA(DataException.permission), reason: '$r');
        expect(f.support.visible, isFalse);
      }
      final owner = FakeBackend(signedInAs: Role.owner);
      await owner.support.setVisible(true);
      expect(owner.support.visible, isTrue);
      await owner.support.setVisible(false);
      expect(owner.support.visible, isFalse);
    });
  });

  group('developer view', () {
    testWidgets('home / sales: sale cards, summary, prices card show ★★★; no number leaks', (t) async {
      await _pumpApp(t, _asDeveloper());
      expect(NumMask.on, isTrue);
      expect(_stars(t), greaterThan(5));
      expect(_leaks(t), isEmpty);
      // Names, dates and karats stay.
      expect(find.textContaining('2026-11-05'), findsWidgets);
    });

    testWidgets('the same screen for the owner and for staff shows the real numbers', (t) async {
      for (final r in [Role.owner, Role.sales]) {
        await _pumpApp(t, FakeBackend(signedInAs: r));
        expect(NumMask.on, isFalse, reason: '$r');
        expect(_leaks(t), isNotEmpty, reason: '$r');
        expect(_stars(t), 0, reason: '$r');
        await t.pumpWidget(const SizedBox());
      }
    });

    testWidgets('sale card expanded: money hidden, invoice sharing off', (t) async {
      await _pumpApp(t, _asDeveloper());
      final card = find.text('طوق').first;
      await t.ensureVisible(card);
      await t.tap(card);
      await t.pump(const Duration(milliseconds: 400));
      expect(_leaks(t), isEmpty);
      expect(_onPressed(t, _pill('إرسال الفاتورة')), isNull);
    });

    testWidgets('new sale form: number fields obscured with ★, readings hidden', (t) async {
      await _pumpApp(t, _asDeveloper());
      await t.ensureVisible(find.text('+ بيع جديد'));
      await t.tap(find.text('+ بيع جديد'));
      await t.pump(const Duration(milliseconds: 500));
      final numeric = t.widgetList<EditableText>(find.byType(EditableText)).where((e) => e.keyboardType.decimal ?? false).toList();
      expect(numeric, isNotEmpty);
      for (final e in numeric) {
        expect(e.obscureText, isTrue);
        expect(e.obscuringCharacter, '★');
      }
      expect(_leaks(t), isEmpty);
    });

    testWidgets('reports: stats ★★★, chart flat without values, bars empty, export off', (t) async {
      await _pumpApp(t, _asDeveloper());
      await _tab(t, 'التقارير');
      expect(_leaks(t), isEmpty);
      expect(_stars(t), greaterThan(3));
      final chart = t.widgetList<CustomPaint>(find.byType(CustomPaint)).map((p) => p.painter).whereType<MonthChartPainter>().single;
      expect(chart.masked, isTrue);
      for (final b in t.widgetList<LinearProgressIndicator>(find.byType(LinearProgressIndicator))) {
        expect(b.value, 0);
      }
      await t.ensureVisible(_pill('PDF'));
      expect(_onPressed(t, _pill('PDF')), isNull);
      expect(_onPressed(t, _pill('Excel')), isNull);
      expect(find.byKey(const ValueKey('exportMasked')), findsOneWidget);
    });

    testWidgets('reports for the owner: chart with values, export on', (t) async {
      await _pumpApp(t, FakeBackend(signedInAs: Role.owner));
      await _tab(t, 'التقارير');
      final chart = t.widgetList<CustomPaint>(find.byType(CustomPaint)).map((p) => p.painter).whereType<MonthChartPainter>().single;
      expect(chart.masked, isFalse);
      expect(find.byKey(const ValueKey('exportMasked')), findsNothing);
      await t.ensureVisible(_pill('PDF'));
      expect(_onPressed(t, _pill('PDF')), isNotNull);
    });

    testWidgets('customers / debts: balances and counts ★★★, names stay, statement off', (t) async {
      await _pumpApp(t, _asDeveloper());
      await _tab(t, 'الزبائن');
      expect(_leaks(t), isEmpty);
      expect(find.textContaining('أبو خالد'), findsWidgets);
      expect(_texts(t).where((s) => s.contains('باقي') && s.contains(NumMask.text)), isNotEmpty);
      await t.ensureVisible(find.byKey(const ValueKey('cust_c1')));
      await t.tap(find.byKey(const ValueKey('cust_c1')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(_leaks(t), isEmpty);
      expect(_onPressed(t, find.byKey(const ValueKey('cuState'))), isNull);
    });

    testWidgets('sweep: purchases, exchange, month view and every settings page stay masked', (t) async {
      // Wide phone layout: the test font's square glyphs overflow some rows at
      // 430 px for every account (not related to the mask).
      await _pumpApp(t, _asDeveloper(), size: const Size(900, 2400));
      Future<void> check(String where) async {
        await t.pump(const Duration(milliseconds: 500));
        expect(_leaks(t), isEmpty, reason: where);
      }

      for (final seg in ['شراء', 'تبديل', 'بيع']) {
        await t.tap(find.text(seg).first);
        await check(seg);
      }
      await t.tap(find.text('شهري').first);
      await check('month');

      await _tab(t, 'الإعدادات');
      for (final (group, rows) in [
        ('tools', ['المخزون', 'المصاريف', 'إغلاق الصندوق اليومي']),
        ('team', ['الموظفون', 'سجل النشاط']),
        ('app', ['الأسعار ومصدرها']),
      ]) {
        await t.tap(find.byKey(ValueKey('groupHeader_$group')));
        await t.pump(const Duration(milliseconds: 400));
        await check('group $group');
        for (final r in rows) {
          await t.ensureVisible(find.byKey(ValueKey('row_$r')));
          await t.tap(find.byKey(ValueKey('row_$r')));
          await t.pump();
          await check(r);
          t.state<NavigatorState>(find.byType(Navigator).last).pop();
          await t.pump(const Duration(milliseconds: 500));
        }
        await t.tap(find.byKey(ValueKey('groupHeader_$group')));
        await t.pump(const Duration(milliseconds: 400));
      }
    });

    testWidgets('owner turns it on: numbers appear live; off again: hidden again', (t) async {
      final f = _asDeveloper();
      await _pumpApp(t, f);
      expect(_leaks(t), isEmpty);
      await f.supportAccess.set(true);
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(NumMask.on, isFalse);
      expect(_leaks(t), isNotEmpty);
      expect(_stars(t), 0);
      await f.supportAccess.set(false);
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(NumMask.on, isTrue);
      expect(_leaks(t), isEmpty);
    });
  });

  group('calendar', () {
    Future<Iterable<SalesRingPainter>> rings(WidgetTester t, {required bool masked}) async {
      NumMask.on = masked;
      await t.pumpWidget(MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => pickDay(context, '2026-11-15', last: '2026-11-20', dayCounts: const {'2026-11-03': 1, '2026-11-10': 4}),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      return t.widgetList<CustomPaint>(find.byType(CustomPaint)).map((p) => p.foregroundPainter).whereType<SalesRingPainter>();
    }

    testWidgets('no activity rings while hidden; rings otherwise', (t) async {
      expect(await rings(t, masked: true), isEmpty);
      await t.pumpWidget(const SizedBox());
      expect((await rings(t, masked: false)).length, 2);
    });
  });

  group('owner settings row «الدعم الفني»', () {
    Future<FakeBackend> pumpSettings(WidgetTester t, FakeBackend f) async {
      await t.binding.setSurfaceSize(const Size(500, 1400));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(ProviderScope(
        overrides: [
          shopConfigProvider.overrideWithValue(_shop),
          dataBackendProvider.overrideWithValue(DataBackend.fake(f)),
          lockStoreProvider.overrideWithValue(InMemoryLockStore()),
        ],
        child: MaterialApp(
          theme: buildTheme(_shop.colors),
          locale: const Locale('ar'),
          builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: w!),
          home: const Scaffold(body: SettingsScreen()),
        ),
      ));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      await t.tap(find.byKey(const ValueKey('groupHeader_team')));
      await t.pumpAndSettle();
      return f;
    }

    const row = ValueKey('row_الدعم الفني');

    testWidgets('owner: off by default, eye toggles it; never mentions the developer', (t) async {
      final f = await pumpSettings(t, FakeBackend(signedInAs: Role.owner));
      expect(find.byKey(row), findsOneWidget);
      final texts = [for (final w in t.widgetList<RichText>(find.descendant(of: find.byKey(row), matching: find.byType(RichText)))) w.text.toPlainText()];
      expect(texts, containsAll(['الدعم الفني', 'السماح للدعم الفني بالاطلاع على الأرقام']));
      for (final s in texts) {
        expect(s, isNot(contains('@')));
        expect(s, isNot(contains('dr.mohammedajaj')));
        expect(s, isNot(contains('مطوّر')));
        expect(s, isNot(contains('مطور')));
      }
      expect(find.descendant(of: find.byKey(row), matching: find.byIcon(Icons.visibility_off_outlined)), findsOneWidget);
      expect(f.supportAccess.visible, isFalse);

      await t.tap(find.byKey(row));
      await t.pumpAndSettle();
      expect(f.supportAccess.visible, isTrue);
      expect(find.descendant(of: find.byKey(row), matching: find.byIcon(Icons.visibility_outlined)), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('supportEye')));
      await t.pumpAndSettle();
      expect(f.supportAccess.visible, isFalse);
    });

    testWidgets('manager and the developer (even with an owner row) do not get the row', (t) async {
      await pumpSettings(t, FakeBackend(signedInAs: Role.manager));
      expect(find.byKey(row), findsNothing);
      await t.pumpWidget(const SizedBox());
      await pumpSettings(t, _asDeveloper());
      expect(find.byKey(row), findsNothing);
    });
  });
}
