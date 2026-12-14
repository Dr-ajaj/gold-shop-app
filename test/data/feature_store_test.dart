import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart';
import 'package:gold_shop_app/features/settings/data/update_service.dart';
import 'package:gold_shop_app/features/settings/updater_providers.dart';

void main() {
  final t0 = DateTime.utc(2026, 12, 14, 10);

  group('FeatureStore («مفاتيح الأدوات», v143)', () {
    test('nothing open by default', () async {
      final f = FeatureStore.memory();
      await f.load();
      expect(f.open, isEmpty);
      expect(f.isOpen(Features.scrap), isFalse);
      expect(f.fetchedAt, isNull);
    });

    test('server answer opens tools and survives a restart (offline)', () async {
      final store = MemoryStore();
      final f = FeatureStore(store);
      await f.apply({'open': ['scrap', 'workshop'], 'server_time': '2026-12-14T10:00:00Z'}, now: t0);
      expect(f.isOpen(Features.scrap), isTrue);
      expect(f.isOpen(Features.repairs), isFalse);

      final again = FeatureStore(store);
      await again.load();
      expect(again.open, {'scrap', 'workshop'});
      expect(again.fetchedAt, t0);
    });

    test('a later answer closes a tool again', () async {
      final f = FeatureStore.memory();
      await f.apply({'open': ['scrap']}, now: t0);
      await f.apply({'open': <String>[]}, now: t0.add(const Duration(minutes: 5)));
      expect(f.isOpen(Features.scrap), isFalse);
    });

    test('an unreadable answer keeps the last one', () async {
      final f = FeatureStore.memory();
      await f.apply({'open': ['scrap']}, now: t0);
      await f.apply('oops', now: t0);
      await f.apply({'open': 'scrap'}, now: t0);
      expect(f.open, {'scrap'});
    });

    test('featureOpenProvider: demo backend shows no new tool', () {
      final c = ProviderContainer(overrides: [dataBackendProvider.overrideWithValue(DataBackend.fake(FakeBackend()))]);
      addTearDown(c.dispose);
      expect(c.read(featureOpenProvider(Features.scrap)), isFalse);
      expect(c.read(featureOpenProvider(Features.workshop)), isFalse);
    });
  });

  group('serverForcedUpdate (min_build of the shop server)', () {
    const known = UpdateInfo(version: '1.3.14', build: 28, minBuild: 27, mandatory: false);

    test('blocks when the server wants the published build', () {
      expect(serverForcedUpdate(known, requiredBuild: 28, currentBuild: 27, graceActive: false), known);
    });
    test('never blocks without a published build that reaches it', () {
      expect(serverForcedUpdate(null, requiredBuild: 28, currentBuild: 27, graceActive: false), isNull);
      expect(serverForcedUpdate(known, requiredBuild: 29, currentBuild: 27, graceActive: false), isNull);
    });
    test('steps aside for the developer grace, an up-to-date build or unknown build', () {
      expect(serverForcedUpdate(known, requiredBuild: 28, currentBuild: 27, graceActive: true), isNull);
      expect(serverForcedUpdate(known, requiredBuild: 27, currentBuild: 27, graceActive: false), isNull);
      expect(serverForcedUpdate(known, requiredBuild: 28, currentBuild: 0, graceActive: false), isNull);
    });
  });
}
