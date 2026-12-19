import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart' show MemoryStore;
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:gold_shop_app/features/settings/whats_new_providers.dart';
import 'package:gold_shop_app/features/settings/widgets/whats_new_sheet.dart';
import 'package:material_ui/material_ui.dart';

/// «شو الجديد»: the store, which entry is offered, and the header chip.
final _shop = ShopConfig.fromJson('dar_dahab', const {'name_ar': 'دار دهب'});

Map<String, Object?> _row(String v, int b, {String? url}) => {'version': v, 'build': b, 'title_ar': 'جديد $v', 'video_url': url};

(ProviderContainer, FakeBackend) _container({int build = 0, Role? role = Role.owner, List<WhatsNewItem> items = const []}) {
  final b = FakeBackend(signedInAs: role);
  b.whatsNew.seedForDemo(items);
  final c = ProviderContainer(
    overrides: [
      shopConfigProvider.overrideWithValue(_shop),
      dataBackendProvider.overrideWithValue(DataBackend.fake(b)),
      appBuildProvider.overrideWithValue(build),
      whatsNewPlayerProvider.overrideWithValue((url) => SizedBox(key: const ValueKey('fakePlayer'), height: 40, child: Text(url))),
    ],
  );
  c.listen(whatsNewProvider, (_, _) {});
  return (c, b);
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Widget _app(ProviderContainer c, Widget body) => UncontrolledProviderScope(
  container: c,
  child: MaterialApp(
    theme: buildTheme(_shop.colors),
    locale: const Locale('ar'),
    supportedLocales: const [Locale('ar')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: Center(child: body))),
  ),
);

void main() {
  group('WhatsNewStore', () {
    test('apply keeps readable rows (newest first) and persists; load reads them back', () async {
      final mem = MemoryStore();
      final s = WhatsNewStore(mem);
      await s.apply({
        'items': [
          _row('1.3.18', 32),
          _row('1.3.19', 33, url: 'https://x.test/v.mp4'),
          {'version': '', 'build': 9},
          {'version': '1.0.0', 'build': 'x'},
          'junk',
        ],
      });
      expect(s.items.map((i) => i.build), [33, 32]);
      expect(s.items.first.videoUrl, 'https://x.test/v.mp4');
      expect(s.items.last.videoUrl, isNull);
      await s.markSeen(32);

      final again = WhatsNewStore(mem);
      await again.load();
      expect(again.items.map((i) => i.version), ['1.3.19', '1.3.18']);
      expect(again.items.first.titleAr, 'جديد 1.3.19');
      expect(again.seen, {32});
    });

    test('unreadable answers leave the last one in place', () async {
      final s = WhatsNewStore.memory();
      await s.apply({
        'items': [_row('1.3.19', 33)],
      });
      for (final bad in [null, 'x', 42, <String, Object?>{}, {'items': 'nope'}]) {
        await s.apply(bad);
      }
      expect(s.items.single.build, 33);
      await s.apply({'items': <Object?>[]});
      expect(s.items, isEmpty);
    });

    test('garbage on disk is ignored', () async {
      final mem = MemoryStore()..data['whats_new'] = '{not json';
      final s = WhatsNewStore(mem);
      await s.load();
      expect(s.items, isEmpty);
      expect(s.seen, isEmpty);
    });

    test('markSeen is remembered and notifies', () async {
      final mem = MemoryStore();
      final s = WhatsNewStore(mem);
      final states = <WhatsNewState>[];
      final sub = s.watch().listen(states.add);
      await s.markSeen(33);
      await s.markSeen(33);
      await sub.cancel();
      expect(s.seen, {33});
      expect(states.last.seen, {33});
      expect((jsonDecode(mem.data['whats_new']!) as Map)['seen'], [33]);
    });
  });

  group('whatsNewProvider', () {
    const i32 = WhatsNewItem(version: '1.3.18', build: 32);
    const i33 = WhatsNewItem(version: '1.3.19', build: 33, videoUrl: 'https://x.test/33.mp4');
    const i34 = WhatsNewItem(version: '1.3.20', build: 34);

    Future<WhatsNewOffer?> offer(ProviderContainer c) async {
      for (var i = 0; i < 3; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      return c.read(whatsNewProvider);
    }

    test('newest entry not above the running build', () async {
      final (c, _) = _container(build: 33, items: [i32, i33, i34]);
      addTearDown(c.dispose);
      final o = await offer(c);
      expect(o?.item.build, 33);
      expect(o?.videoUrl, 'https://x.test/33.mp4');
    });

    test('only the newest applicable entry; once seen, older ones stay hidden', () async {
      final (c, b) = _container(build: 33, items: [i32, i33]);
      addTearDown(c.dispose);
      expect((await offer(c))?.item.build, 33);
      await b.whatsNew.markSeen(33);
      expect(await offer(c), isNull);
    });

    test('build unknown (0) → every entry counts; default video address', () async {
      final (c, _) = _container(items: [i32, i34]);
      addTearDown(c.dispose);
      final o = await offer(c);
      expect(o?.item.build, 34);
      expect(o?.videoUrl, defaultWhatsNewVideoUrl('dar_dahab', '1.3.20'));
      expect(o?.videoUrl, endsWith('/whats-new/1.3.20.mp4'));
    });

    test('only entries above the running build → null', () async {
      final (c, _) = _container(build: 33, items: [i34]);
      addTearDown(c.dispose);
      expect(await offer(c), isNull);
    });

    test('signed out → null', () async {
      final (c, _) = _container(role: null, items: [i33]);
      addTearDown(c.dispose);
      expect(await offer(c), isNull);
    });

    test('demo tools preview seeds one entry; the plain demo none', () {
      expect(FakeBackend(openTools: true).whatsNew.items.single.version, '1.3.19');
      expect(FakeBackend().whatsNew.items, isEmpty);
    });
  });

  group('WhatsNewChip', () {
    testWidgets('hidden with nothing to offer', (t) async {
      final (c, _) = _container();
      addTearDown(c.dispose);
      await t.pumpWidget(_app(c, const WhatsNewChip()));
      await _settle(t);
      expect(find.byKey(const ValueKey('whatsNewChip')), findsNothing);
    });

    testWidgets('shown with an entry; the sheet plays it and closing marks it seen', (t) async {
      final (c, b) = _container(items: const [WhatsNewItem(version: '1.3.19', build: 33, titleAr: 'أدوات جديدة')]);
      addTearDown(c.dispose);
      await t.pumpWidget(_app(c, const WhatsNewChip()));
      await _settle(t);
      expect(find.byKey(const ValueKey('whatsNewChip')), findsOneWidget);
      expect(find.bySemanticsLabel('شو الجديد'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('whatsNewChip')));
      await _settle(t);
      expect(find.byKey(const ValueKey('whatsNewSheet')), findsOneWidget);
      expect(find.text('أدوات جديدة'), findsOneWidget);
      expect(find.byKey(const ValueKey('fakePlayer')), findsOneWidget);
      expect(find.text(defaultWhatsNewVideoUrl('dar_dahab', '1.3.19')), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('whatsNewDone')));
      await _settle(t);
      expect(find.byKey(const ValueKey('whatsNewSheet')), findsNothing);
      expect(b.whatsNew.seen, {33});
      expect(find.byKey(const ValueKey('whatsNewChip')), findsNothing);
    });

    testWidgets('a video that cannot play offers to open it outside', (t) async {
      final (c, _) = _container();
      addTearDown(c.dispose);
      await t.pumpWidget(
        _app(c, WhatsNewVideo(url: 'https://x.test/v.mp4', controllerFor: (_) => throw UnsupportedError('no player'), videoExists: (_) async => null)),
      );
      await _settle(t);
      expect(find.text('ما قدرت شغّل الفيديو هون'), findsOneWidget);
      expect(find.byKey(const ValueKey('whatsNewOpenVideo')), findsOneWidget);
    });

    testWidgets('no video at the address (404): no open-video button at all', (t) async {
      final (c, _) = _container();
      addTearDown(c.dispose);
      await t.pumpWidget(
        _app(c, WhatsNewVideo(url: 'https://x.test/v.mp4', controllerFor: (_) => throw UnsupportedError('404'), videoExists: (_) async => false)),
      );
      await _settle(t);
      expect(find.byKey(const ValueKey('whatsNewNoVideo')), findsOneWidget);
      expect(find.byKey(const ValueKey('whatsNewOpenVideo')), findsNothing);
      expect(find.text('ما قدرت شغّل الفيديو هون'), findsNothing);
    });
  });
}
