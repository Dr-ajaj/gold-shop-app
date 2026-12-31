/// Saudi app: tapping the open tab goes back one page, swiping switches tabs
/// or goes back, and a changed window asks before it closes.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:gold_shop_app/app/app.dart';
import 'package:gold_shop_app/app/back_steps.dart';
import 'package:gold_shop_app/app/bottom_nav.dart';
import 'package:gold_shop_app/app/router.dart';
import 'package:gold_shop_app/app/shell.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';
import 'package:gold_shop_app/app/tab_transitions.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/settings/data/app_lock.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:gold_shop_app/features/settings/widgets/kit.dart';
import 'package:material_ui/material_ui.dart';

final _shop = ShopConfig.fromJson('dar_dahab', const {'name_ar': 'محل تجريبي', 'country': 'SA'});

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _pump(WidgetTester t, {required bool saudi, BackSteps? steps}) async {
  HomeShop.saudi = Terms.saudi = saudi;
  addTearDown(() => HomeShop.saudi = Terms.saudi = false);
  t.view.physicalSize = const Size(393, 852);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final fake = FakeBackend(signedInAs: Role.owner);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        shopConfigProvider.overrideWithValue(_shop),
        lockStoreProvider.overrideWithValue(InMemoryLockStore()),
        biometricProvider.overrideWithValue(_NoBiometric()),
        dataBackendProvider.overrideWithValue(DataBackend.fake(fake)),
      ],
      child: GoldShopApp(router: _router = buildRouter(auth: fake.auth, steps: steps)),
    ),
  );
  await _settle(t);
}

late GoRouter _router;

int _tab(WidgetTester t) => t.widget<BottomNav>(find.byType(BottomNav)).index;
Finder _navLabel(String s) => find.descendant(of: find.byType(BottomNav), matching: find.text(s));

Future<void> _swipe(WidgetTester t, double dx) async {
  await t.flingFrom(Offset(196, 420), Offset(dx, 0), 1500);
  await _settle(t);
}

void main() {
  testWidgets('swipe switches tabs; on a page it goes back; re-tap goes back one page', (t) async {
    await _pump(t, saudi: true);
    expect(_tab(t), 0);
    await _swipe(t, 250); // Arabic: the next tab is on the left
    expect(_tab(t), 1);
    await _swipe(t, -250);
    expect(_tab(t), 0);

    await t.tap(_navLabel('العملاء'));
    await _settle(t);
    final ctx = t.element(find.byType(Scrollable).hitTestable().first);
    void open(String s) => Navigator.of(ctx).push(MaterialPageRoute<void>(builder: (_) => Scaffold(body: Center(child: Text(s)))));
    open('page one');
    await _settle(t);
    open('page two');
    await _settle(t);
    await t.tap(_navLabel('العملاء'));
    await _settle(t);
    expect(find.text('page one'), findsOneWidget);
    expect(find.text('page two'), findsNothing);
    await _swipe(t, -250);
    expect(find.text('page one'), findsNothing);
    expect(_tab(t), 2);
  });

  testWidgets('the sections move with the finger, slowly and back again', (t) async {
    await _pump(t, saudi: true);
    await t.tap(_navLabel('العملاء'));
    await _settle(t);
    final g = await t.startGesture(const Offset(60, 700));
    await g.moveBy(const Offset(30, 0)); // the touch is taken from here
    await t.pump();
    await g.moveBy(const Offset(50, 0));
    await t.pump();
    // The page's title (first in the tree; the tab's label stays put). It may
    // leave the screen as it slides, so it is not asked to be hittable.
    final one = t.getTopLeft(find.text('العملاء').first).dx;
    await g.moveBy(const Offset(40, 0));
    await t.pump();
    expect(t.getTopLeft(find.text('العملاء').first).dx - one, closeTo(40, .1), reason: 'exactly as far as the finger');
    expect(_tab(t), 2, reason: 'nothing is chosen while the finger is down');
    // Let go before the middle: it comes back.
    await t.pump(const Duration(milliseconds: 300));
    await g.moveBy(Offset.zero, timeStamp: const Duration(seconds: 2));
    await g.up(timeStamp: const Duration(seconds: 2));
    await _settle(t);
    expect(_tab(t), 2);
    // Slowly past the middle: the next one stays.
    final h = await t.startGesture(const Offset(60, 700));
    for (var i = 1; i <= 26; i++) {
      await h.moveBy(const Offset(10, 0), timeStamp: Duration(milliseconds: 60 * i));
      await t.pump(const Duration(milliseconds: 60));
    }
    await h.moveBy(Offset.zero, timeStamp: const Duration(seconds: 3));
    await h.up(timeStamp: const Duration(seconds: 3));
    await _settle(t);
    expect(_tab(t), 3);
  });

  testWidgets('quick flicks in a row pass a section each', (t) async {
    await _pump(t, saudi: true);
    await t.tap(_navLabel('التقارير'));
    await _settle(t);
    for (var i = 0; i < 2; i++) {
      await t.flingFrom(const Offset(100, 700), const Offset(200, 0), 2000);
      await t.pump(const Duration(milliseconds: 200)); // as quick as a thumb can
    }
    await _settle(t);
    expect(_tab(t), 3);
  });

  testWidgets('an opened page goes back under the finger, or stays', (t) async {
    await _pump(t, saudi: true);
    await t.tap(_navLabel('العملاء'));
    await _settle(t);
    final ctx = t.element(find.byType(Scrollable).hitTestable().first);
    Navigator.of(ctx).push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Align(alignment: Alignment.topRight, child: Text('page one')))));
    await _settle(t);
    final g = await t.startGesture(const Offset(350, 420));
    await g.moveBy(const Offset(-30, 0));
    await t.pump();
    final from = t.getTopLeft(find.text('page one')).dx;
    await g.moveBy(const Offset(-80, 0));
    await t.pump();
    expect(t.getTopLeft(find.text('page one')).dx - from, closeTo(-80, .5));
    await g.moveBy(Offset.zero, timeStamp: const Duration(seconds: 2));
    await g.up(timeStamp: const Duration(seconds: 2));
    await _settle(t);
    expect(find.text('page one'), findsOneWidget);
    // The other way does nothing on an opened page.
    await _swipe(t, 250);
    expect((find.text('page one').evaluate().length, _tab(t)), (1, 2));
    await _swipe(t, -250);
    expect(find.text('page one'), findsNothing);
  });

  testWidgets('الرئيسية: the options inside move first, then the section', (t) async {
    await _pump(t, saudi: true);
    // The test font is wider than the app's.
    final report = FlutterError.onError!;
    FlutterError.onError = (d) => '${d.exception}'.contains('overflowed') ? null : report(d);
    addTearDown(() => FlutterError.onError = report);
    MainSegment seg() => ProviderScope.containerOf(t.element(find.byType(BottomNav))).read(mainSegmentProvider);
    SaleMode mode() => ProviderScope.containerOf(t.element(find.byType(BottomNav))).read(saleModeProvider);
    await t.drag(find.byType(CustomScrollView).first, const Offset(0, -330));
    await _settle(t);
    final summary = t.getCenter(find.byKey(const ValueKey('salesSummary')).first);
    Future<void> right(Offset at) async {
      await t.flingFrom(Offset(100, at.dy), const Offset(220, 0), 1500);
      await _settle(t);
    }

    expect((mode(), seg(), _tab(t)), (SaleMode.day, MainSegment.sale, 0));
    await right(summary);
    expect((mode(), seg(), _tab(t)), (SaleMode.month, MainSegment.sale, 0));
    await right(summary);
    expect((mode(), seg(), _tab(t)), (SaleMode.month, MainSegment.buy, 0));
    await right(summary);
    expect((seg(), _tab(t)), (MainSegment.exchange, 0));
    await t.drag(find.byType(CustomScrollView).first, const Offset(0, 600));
    await _settle(t);
    await right(const Offset(0, 60)); // on the page's head, not in a typing field
    FlutterError.onError = report;
    expect(_tab(t), 1, reason: 'nothing left inside: the next section');
  });

  testWidgets('each tab comes in from its own side, «الورشة» and «الإعدادات» too', (t) async {
    late StateSetter set;
    var tab = 4; // workshop
    HomeShop.saudi = true;
    addTearDown(() => HomeShop.saudi = false);
    await t.pumpWidget(
      Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (_, s) {
            set = s;
            return SlidingBranchContainer(currentIndex: tab, order: tabOrder, children: [for (var i = 0; i < 5; i++) Text('tab $i', key: ValueKey('t$i'))]);
          },
        ),
      ),
    );
    Future<double> go(int to) async {
      set(() => tab = to);
      await t.pump();
      await t.pump(const Duration(milliseconds: 16));
      final x = t.getTopLeft(find.byKey(ValueKey('t$to'))).dx;
      await t.pumpAndSettle();
      return x;
    }

    // «الإعدادات» stands left of «الورشة» in the bar: it enters from the left.
    expect(await go(3), lessThan(0));
    expect(await go(4), greaterThan(0));
    expect(await go(2), greaterThan(0));
  });

  testWidgets('back: page → its section → الرئيسية → out of the app', (t) async {
    final steps = BackSteps(tabs: 5);
    await _pump(t, saudi: true, steps: steps);
    steps.attach(_router);
    addTearDown(steps.detach);
    Future<bool> back() async {
      final handled = await _router.routerDelegate.popRoute();
      await _settle(t);
      return handled;
    }

    expect(steps.depth, 0);
    await t.tap(_navLabel('العملاء'));
    await _settle(t);
    await t.tap(_navLabel('الإعدادات'));
    await _settle(t);
    expect(steps.depth, 1, reason: 'sections do not pile up');
    final ctx = t.element(find.byType(Scrollable).hitTestable().first);
    Navigator.of(ctx).push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('page one'))));
    await _settle(t);
    expect(steps.depth, 2);
    expect(await back(), isTrue);
    expect((find.text('page one').evaluate().isEmpty, _tab(t), steps.depth), (true, 4, 1), reason: 'still in الإعدادات, the fifth in the bar');
    expect(await back(), isTrue);
    expect((_tab(t), steps.depth), (0, 0), reason: 'straight to الرئيسية');
    expect(await back(), isFalse, reason: 'the phone closes the app');
  });

  testWidgets('back closes an open window first', (t) async {
    final steps = BackSteps(tabs: 5);
    await _pump(t, saudi: true, steps: steps);
    steps.attach(_router);
    addTearDown(steps.detach);
    showDialog<void>(context: t.element(find.byType(BottomNav)), builder: (_) => const AlertDialog(title: Text('window')));
    await _settle(t);
    expect(steps.depth, 1);
    await _router.routerDelegate.popRoute();
    await _settle(t);
    expect((find.text('window').evaluate().isEmpty, steps.depth), (true, 0));
  });

  testWidgets('a changed window asks before closing', (t) async {
    await _pump(t, saudi: true);
    final ctx = t.element(find.byType(BottomNav));
    final c = TextEditingController(text: 'old');
    showShopSheet<void>(ctx, (_) => TextField(controller: c));
    await _settle(t);
    await t.tapAt(const Offset(20, 20)); // unchanged: closes
    await _settle(t);
    expect(find.byType(TextField), findsNothing);

    showShopSheet<void>(ctx, (_) => TextField(controller: c));
    await _settle(t);
    await t.enterText(find.byType(TextField), 'new');
    await t.tapAt(const Offset(20, 20));
    await _settle(t);
    expect(find.text('تجاهل التغييرات؟'), findsOneWidget);
    await t.tap(find.text('إلغاء'));
    await _settle(t);
    expect(find.text('new'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('closeX')));
    await _settle(t);
    await t.tap(find.text('تجاهل'));
    await _settle(t);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('a moving section is cut at the content area: the tab bar stays on top', (t) async {
    await _pump(t, saudi: true);
    // Like the Syrian app's SlidingBranchContainer: the pages (and the pages
    // pushed inside them) never paint over the tab bar or the side rail.
    final pager = find.byKey(const ValueKey('tabSwipe'));
    final clip = find.ancestor(of: pager, matching: find.byType(ClipRect));
    expect(find.descendant(of: find.byType(FingerBranchContainer), matching: clip), findsOneWidget);
    expect(find.ancestor(of: find.byType(BottomNav), matching: find.byType(FingerBranchContainer)), findsNothing);
  });

  testWidgets('the Syrian app is unchanged: no swipe', (t) async {
    await _pump(t, saudi: false);
    await _swipe(t, 250);
    expect(_tab(t), 0);
  });
}

class _NoBiometric implements BiometricAuth {
  @override
  Future<Set<BiometricKind>> available() async => {};
  @override
  Future<bool> authenticate(String reasonAr) async => false;
}
