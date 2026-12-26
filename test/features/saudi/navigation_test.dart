/// Saudi app: tapping the open tab goes back one page, swiping switches tabs
/// or goes back, and a changed window asks before it closes.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/app/app.dart';
import 'package:gold_shop_app/app/bottom_nav.dart';
import 'package:gold_shop_app/app/router.dart';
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

Future<void> _pump(WidgetTester t, {required bool saudi}) async {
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
      child: GoldShopApp(router: buildRouter(auth: fake.auth)),
    ),
  );
  await _settle(t);
}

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
