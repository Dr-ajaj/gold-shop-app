/// A real Saudi shop (shop.json `country: SA`), as opposed to «حساب العرض»:
/// what it saves on the device and sends to its server.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/pieces/piece_photos.dart';
import 'package:gold_shop_app/data/prices/live_prices_service.dart';
import 'package:gold_shop_app/data/showcase.dart';
import 'package:gold_shop_app/data/supabase/supabase_backend.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart';
import 'package:gold_shop_app/features/sales/sale_drafts.dart';
import 'package:gold_shop_app/features/sales/sale_form_logic.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

const _shop = '11111111-1111-4111-8111-111111111111';
final _jpg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 1, 2, 3]);

void saudiShop() {
  HomeShop.saudi = true;
  Terms.saudi = true;
  addTearDown(() => HomeShop.saudi = Terms.saudi = false);
}

ShopPiece _piece({String id = 'p1', Uint8List? photo}) =>
    ShopPiece(id: id, number: 0, name: 'خاتم', category: PieceCategory.rings, karat: 21, weight: 3.5, makingUsd: 4, photo: photo);

String _jwt() {
  String part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  final exp = DateTime.now().add(const Duration(hours: 2)).millisecondsSinceEpoch ~/ 1000;
  return '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'sub': 'u1', 'exp': exp, 'session_id': 's1', 'role': 'authenticated'})}.x';
}

void main() {
  group('config', () {
    test('country: Syria unless shop.json says otherwise', () {
      expect(ShopConfig.fromJson('a', const {'name_ar': 'أ'}).isSaudi, isFalse);
      expect(ShopConfig.fromJson('a', const {'name_ar': 'أ', 'country': 'SA'}).isSaudi, isTrue);
      expect(ShopConfig.fromJson('a', const {'name_ar': 'أ', 'country': 'sa'}).isSaudi, isTrue);
    });

    test('riyals are shown until another currency is chosen; the lira is back to choose (§74)', () {
      expect(const ShopSettings().displayCurrency, DisplayCurrency.usd);
      expect(shownCurrencies, DisplayCurrency.values);
      saudiShop();
      expect(const ShopSettings().displayCurrency, DisplayCurrency.sar);
      expect(const ShopSettings().withDisplayCurrency(DisplayCurrency.usd).displayCurrency, DisplayCurrency.usd);
      expect(shownCurrencies, contains(DisplayCurrency.syp));
    });

    test('closing the showcase goes back to the wording of the shop', () {
      Showcase.start();
      Showcase.stop();
      expect(Terms.saudi, isFalse);
      saudiShop();
      Showcase.start();
      Showcase.stop();
      expect(Terms.saudi, isTrue);
    });
  });

  group('gold price', () {
    LivePricesService make(FakeBackend b, Fetch f) =>
        LivePricesService(settings: b.settings, snapshots: b.priceSnapshots, clock: b.clock, fetch: f, saudi: true, server: () async => throw StateError('no server fetch'));

    test('comes from the world price alone and is stored', () async {
      final b = FakeBackend(signedInAs: Role.owner, seed: false);
      final asked = <Uri>[];
      final p = make(b, (u) async {
        asked.add(u);
        return '{"spot_usd_oz": 3110.34768}';
      });
      await p.refresh();
      expect(asked, [WorldGoldParser.url]);
      expect(p.current.goldStatus, SourceStatus.ok);
      expect(p.current.gold[21]!.usdSell, 87.5);
      expect(p.current.fx, isNull);
      expect(b.snapshotsT.single.source, PriceSourceKind.world);
      expect(b.snapshotsT.single.toRow('s')['source'], 'world');
    });

    test('a failure keeps the last price; a typed price wins', () async {
      final b = FakeBackend(signedInAs: Role.owner, seed: false);
      var answer = '{"spot_usd_oz": 3110.34768}';
      final p = make(b, (u) async => answer.isEmpty ? throw http.ClientException('offline') : answer);
      await p.refresh();
      answer = '';
      await p.refresh();
      expect((p.current.goldStatus, p.current.gold[24]!.usdBuy), (SourceStatus.offline, 100.0));
      answer = '<html>';
      await p.refresh();
      expect((p.current.goldStatus, p.current.gold[24]!.usdBuy), (SourceStatus.formatChanged, 100.0));
      await p.setManual(gold: {24: const KaratPrice(usdBuy: 90, usdSell: 95)});
      expect(p.current.gold[24]!.usdSell, 95);
      expect(p.current.gold[21]!.usdSell, 87.5);
    });
  });

  group('display pieces', () {
    late FakeBackend b;
    late List<(String, String, Map<String, Object?>)> sent;
    late MemoryStore store;
    setUp(() {
      b = FakeBackend(signedInAs: Role.owner, seed: false);
      store = MemoryStore();
      b.pieces.photos = PiecePhotos(store: store);
      sent = [];
      b.writeHook = (t, k, r) => sent.add((t, k, r));
    });

    test('the photo is kept on the device and sent after its piece', () async {
      final x = await b.pieces.save(_piece(photo: _jpg));
      expect(x.photo, isNull);
      expect(x.photoPath, startsWith('p1/'));
      expect(x.number, 1001);
      expect([for (final s in sent) s.$2], ['upsert', 'photo']);
      expect(sent.first.$3.containsKey('sale_id'), isFalse);
      expect(jsonEncode(sent.first.$3), isNot(contains('photo":')));
      expect(await b.pieces.photos!.read(x.photoPath!), _jpg);
      expect(await PiecePhotos(store: store).read(x.photoPath!), _jpg, reason: 'after a restart');
    });

    test('an edit keeps the photo; a new photo replaces it; delete removes both', () async {
      final x = await b.pieces.save(_piece(photo: _jpg));
      sent.clear();
      final y = await b.pieces.save(x.copyWith(name: 'خاتم آخر'));
      expect(y.photoPath, x.photoPath);
      expect([for (final s in sent) s.$2], ['upsert']);
      sent.clear();
      final z = await b.pieces.save(y.copyWith(photo: () => Uint8List.fromList([0x89, 0x50, 0x4E, 0x47])));
      expect(z.photoPath, allOf(endsWith('.png'), isNot(x.photoPath)));
      expect([for (final s in sent) s.$2], ['upsert', 'photo', 'photo_delete']);
      sent.clear();
      await b.pieces.delete(z.id);
      expect(b.pieces.available, isEmpty);
      expect([for (final s in sent) s.$2], ['upsert', 'photo_delete']);
      expect(sent.first.$3['deleted_at'], isNotNull);
    });

    test('a photo over the limit is refused before anything is saved', () async {
      await expectLater(b.pieces.save(_piece(photo: Uint8List(PiecePhotos.maxBytes + 1))), throwsA(isA<DataException>()));
      expect(b.pieces.piecesT, isEmpty);
      expect(sent, isEmpty);
    });

    test('sold, then back when the sale is deleted; unknown sale = sold', () async {
      await b.pieces.save(_piece());
      await b.sales.add(const Sale(id: 's1', date: '2026-11-05', karat: 21, price: 80, weight: 3.5, receivedUsd: 300));
      await b.pieces.markSold('p1', 's1');
      expect(b.pieces.available, isEmpty);
      expect(sent.last.$2, 'piece_sold');
      expect(sent.last.$3, {'id': 'p1', 'sale_id': 's1'});
      await b.sales.delete('s1');
      expect(b.pieces.available, hasLength(1));
      b.pieces.piecesT['p1'] = b.pieces.piecesT['p1']!.copyWith(saleId: () => 'of-another-employee');
      expect(b.pieces.available, isEmpty);
    });

    test('row round trip', () {
      final r = {..._piece().copyWith(photoPath: () => 'p1/a.jpg').toRow(), 'number': 1005, 'sale_id': 's1', 'created_at': '2026-12-24T10:00:00Z'};
      final x = ShopPiece.fromRow((jsonDecode(jsonEncode(r)) as Map).cast());
      expect((x.number, x.category, x.weight, x.makingUsd, x.photoPath, x.saleId), (1005, PieceCategory.rings, 3.5, 4.0, 'p1/a.jpg', 's1'));
      expect(ShopPiece.fromRow((jsonDecode(jsonEncode(x.toJson())) as Map).cast()).createdAt, x.createdAt);
    });
  });

  group('drafts', () {
    test('every field survives saving', () {
      final d = SaleDraft(
        id: 'd1', savedAt: DateTime(2026, 12, 24, 9), date: '2026-12-24', dateAuto: false, karat: 18, priceText: '330.5', priceAuto: false,
        weightText: '٤٫٢', rateText: '1', feeText: '2', feeUsd: true, note: 'سوار', owedText: '10', customerId: 'c1', totalText: '900', totalAuto: false,
        eurText: '4.01', unit: 3.75,
        lines: const [PayLineDraft(method: PayMethod.mada, currency: Currency.sar, amountText: '500'), PayLineDraft(method: PayMethod.tabby, currency: Currency.eur, amountText: '7')],
        pieces: const [BasketPiece(karat: 21, price: 88, weight: 2, fee: .1, note: 'خاتم')],
        shown: [_piece(), null], picked: _piece(id: 'p2'),
      );
      final row = DraftRow.fromRow((jsonDecode(jsonEncode(d.toRow().toJson())) as Map).cast());
      final x = SaleDraft.fromRow(row);
      expect(jsonEncode(x.toRow().data), jsonEncode(d.toRow().data));
      expect((x.savedAt, x.title, x.goldValue, x.shown.length, x.picked!.id), (d.savedAt, d.title, d.goldValue, 2, 'p2'));
      expect((x.lines.first.method, x.lines.last.currency), (PayMethod.mada, Currency.eur));
    });

    test('staff see their own, the owner sees all', () async {
      final b = FakeBackend(signedInAs: Role.sales, seed: false);
      await b.drafts.save(DraftRow(id: 'mine', savedAt: DateTime(2026), data: const {}));
      b.drafts.draftsT['other'] = DraftRow(id: 'other', savedAt: DateTime(2026, 2), data: const {}, createdBy: 'someone');
      expect([for (final d in await b.drafts.watchDrafts().first) d.id], ['mine']);
      b.auth.signInAs(Role.owner);
      expect([for (final d in await b.drafts.watchDrafts().first) d.id], ['other', 'mine']);
    });
  });

  test('activity lines are in riyals for a Saudi shop only', () {
    final sale = {'new': {'note': 'عقد', 'weight': 5, 'received_usd': 100}};
    expect(activitySummary('sales', sale), 'بيع: عقد · 5.00 غ · 100.00 \$');
    expect(activitySummary('workshop_moves', const {}), 'workshop_moves');
    saudiShop();
    expect(activitySummary('sales', sale), 'بيع: عقد · 5.00 جم · 375.00 ر.س');
    expect(activitySummary('workshop_moves', const {}), 'حركة ورشة');
    expect(activitySummary('display_pieces', {'new': {'name': 'خاتم', 'weight': 3}}), 'المعروضات: خاتم · 3.00 جم');
  });

  group('server', () {
    late List<http.Request> calls;
    late Map<String, Object?> tables;
    late int photoStatus;
    Map<String, Object?>? limits; // my_features().limits
    var pieceFull = false; // the server refuses pieces

    Future<SupabaseBackend> open(KeyValueStore store) async {
      final client = sb.SupabaseClient(
        'https://shop.example.test',
        'key',
        httpClient: MockClient((r) async {
          calls.add(r);
          final path = r.url.path;
          http.Response json(Object? o, [int s = 200]) => http.Response(jsonEncode(o), s, headers: {'content-type': 'application/json; charset=utf-8'}, request: r);
          if (path.startsWith('/storage/')) {
            if (r.method == 'GET') return http.Response.bytes(_jpg, 200, request: r);
            return photoStatus == 200 ? json(r.method == 'DELETE' ? [] : {'Key': 'x', 'Id': 'x'}) : json({'statusCode': '$photoStatus', 'error': 'x', 'message': 'no'}, photoStatus);
          }
          if (path.contains('/rpc/access_status')) {
            return json({'developer': false, 'shop_id': _shop, 'member': {'id': 'm1', 'shop_id': _shop, 'email': 'o@example.test', 'role': 'owner', 'user_id': 'u1', 'active': true}, 'license': null});
          }
          if (path.contains('/rpc/my_features')) return json({'open': ['display_pieces', 'sale_drafts'], 'known': ['display_pieces', 'sale_drafts'], 'limits': ?limits});
          // This stand-in has no v166 save_records and no v169 sync_changes.
          if (path.contains('/rpc/save_records') || path.contains('/rpc/sync_changes')) return http.Response('{"code": "PGRST202", "message": "no such function"}', 404, headers: {'content-type': 'application/json'}, request: r);
          if (path.contains('/rpc/')) return json({});
          if (r.method == 'GET') return json(r.url.queryParameters.containsKey('id') && r.url.queryParameters['id']!.startsWith('gt.') ? [] : tables[path.split('/').last] ?? []);
          if (pieceFull && path.endsWith('/display_pieces')) return json({'code': 'P0001', 'message': 'feature_limit_reached', 'details': '1000', 'hint': 'pieces'}, 400);
          return http.Response('', 201, request: r);
        }),
      );
      addTearDown(client.dispose);
      final jwt = _jwt();
      await client.auth.setInitialSession(jsonEncode({
        'access_token': jwt, 'token_type': 'bearer', 'expires_in': 7200, 'refresh_token': 'r',
        'user': {'id': 'u1', 'aud': 'authenticated', 'app_metadata': {}, 'user_metadata': {}, 'email': 'o@example.test', 'created_at': '2026-01-01T00:00:00Z'},
      }));
      final b = await SupabaseBackend.open(client: client, store: store);
      addTearDown(b.engine.dispose);
      return b;
    }

    Future<void> settle(SupabaseBackend b) async {
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await b.engine.syncNow();
        if (b.queue.pending == 0) break;
      }
      await b.engine.syncNow();
    }

    List<String> writes() => [for (final r in calls) if (r.method != 'GET' && !RegExp('rpc/(?!mark)').hasMatch(r.url.path)) '${r.method} ${r.url.path}'];

    setUp(() {
      calls = [];
      tables = {};
      photoStatus = 200;
      limits = null;
      pieceFull = false;
    });

    test('piece, photo, sale and draft all reach the server and come back', () async {
      saudiShop();
      final store = MemoryStore();
      final b = await open(store);
      await settle(b);
      expect(b.data.pieces, isNotNull);
      // «الأفرع» and «لوحة المالك» read it: without it they stayed locked
      // with the tools open (owner, 2026-12-29).
      expect(b.data.branches, same(b.local.branches));
      expect(b.data.branches, isNotNull);
      expect(b.local.features.isOpen(Features.saleDrafts), isTrue);
      calls.clear();

      final x = await b.local.pieces.save(_piece(photo: _jpg));
      await b.local.sales.add(const Sale(id: 's1', date: '2026-12-24', karat: 21, price: 80, weight: 3.5, receivedUsd: 300,
          payments: [PaymentLine(method: PayMethod.mada, currency: Currency.sar, amount: 1125, perUsd: 3.75)]));
      await b.local.pieces.markSold('p1', 's1');
      await b.local.drafts.save(DraftRow(id: 'd1', savedAt: DateTime(2026, 12, 24), data: const {'weight': '3'}));
      await settle(b);
      expect(b.queue.rejected, isEmpty);
      expect(b.queue.pending, 0);
      expect(writes(), [
        'POST /rest/v1/display_pieces',
        'POST /storage/v1/object/pieces/$_shop/${x.photoPath}',
        'POST /rest/v1/sales',
        'DELETE /rest/v1/sale_payments',
        'POST /rest/v1/sale_payments',
        'POST /rest/v1/rpc/mark_piece_sold',
        'POST /rest/v1/sale_drafts',
      ]);
      final pay = (jsonDecode(calls.firstWhere((r) => r.method == 'POST' && r.url.path.endsWith('sale_payments')).body) as List).single as Map;
      expect((pay['method'], pay['currency'], pay['amount'], pay['rate']), ('mada', 'SAR', 1125, 3.75));

      // The server's rows replace the cache, and a restart offline keeps them.
      tables = {
        'display_pieces': [{..._piece(id: 'p9').toRow(), 'number': 1009, 'photo_path': 'p9/z.jpg'}, {..._piece(id: 'gone').toRow(), 'deleted_at': '2026-12-24T00:00:00Z'}],
        'sale_drafts': [{'id': 'd9', 'saved_at': '2026-12-24T00:00:00Z', 'data': {'weight': '9'}, 'created_by': 'u2'}],
      };
      await b.engine.syncNow();
      expect(b.local.pieces.available.single.number, 1009);
      expect((await b.local.drafts.watchDrafts().first).single.id, 'd9');
      expect(await b.local.pieces.photos!.read('p9/z.jpg'), _jpg, reason: 'downloaded when shown');
      await b.saveCache();
      final again = await open(store);
      expect(again.local.pieces.piecesT.keys, ['p9']);
      expect(again.local.drafts.draftsT.keys, ['d9']);
    });

    test('a refused photo is set aside; the rest still goes', () async {
      saudiShop();
      final b = await open(MemoryStore());
      await settle(b);
      photoStatus = 413;
      await b.local.pieces.save(_piece(photo: _jpg));
      await b.local.drafts.save(DraftRow(id: 'd1', savedAt: DateTime(2026), data: const {}));
      await settle(b);
      expect(b.queue.pending, 0);
      expect(b.queue.rejected.single.kind, 'photo');
      expect(writes(), contains('POST /rest/v1/sale_drafts'));
    });

    test('the version limits come from the server and hold offline', () async {
      saudiShop();
      limits = {'display_pieces': {'pieces': 1, 'categories': 5}};
      final store = MemoryStore();
      final b = await open(store);
      await settle(b);
      expect(b.local.features.limit('display_pieces', 'pieces'), 1);
      expect(b.local.features.limit('display_pieces', 'designs'), isNull);
      await b.local.pieces.save(_piece());
      await expectLater(b.local.pieces.save(_piece(id: 'p2')), throwsA(isA<DataException>()));
      await settle(b);
      final again = FeatureStore(store);
      await again.load();
      expect(again.limit('display_pieces', 'pieces'), 1);
    });

    test('a piece another device was faster to add is set aside; the rest still goes', () async {
      saudiShop();
      final b = await open(MemoryStore());
      await settle(b);
      pieceFull = true;
      await b.local.pieces.save(_piece());
      await b.local.drafts.save(DraftRow(id: 'd1', savedAt: DateTime(2026), data: const {}));
      await b.engine.syncNow();
      expect(b.engine.current.lastError, contains('للقطع المعروضة في نسختك (1000)'));
      expect(b.queue.rejected.single.table, 'display_pieces');
      expect(writes(), contains('POST /rest/v1/sale_drafts'));
    });

    test('a busy photo store is tried again', () async {
      saudiShop();
      final b = await open(MemoryStore());
      await settle(b);
      photoStatus = 503;
      await b.local.pieces.save(_piece(photo: _jpg));
      await settle(b);
      expect(b.queue.ops.single.kind, 'photo');
      photoStatus = 200;
      await settle(b);
      expect(b.queue.pending, 0);
      expect(b.queue.rejected, isEmpty);
    });

    test('a shop that is not Saudi never asks for the new tables', () async {
      final b = await open(MemoryStore());
      await settle(b);
      expect(b.data.pieces, isNull);
      expect(b.data.drafts, isNull);
      expect(b.data.branches, isNull);
      expect(b.snapshotJson().keys, isNot(contains('display_pieces')));
      expect([for (final r in calls) r.url.path].where((p) => p.contains('display_pieces') || p.contains('sale_drafts')), isEmpty);
    });
  });
}
