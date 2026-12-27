/// The whole way back: a shop's encrypted copy → a new server made by
/// tool/server_setup.py → the app of the owner restores it → every record is
/// the same. The app talks to a real local Postgres, with the server's own
/// rules, through a small stand-in for Supabase's web address.
///
/// Needs a throwaway Postgres (skipped without it):
///   PGHOST=/tmp/pg PGPORT=5499 PGUSER=postgres flutter test test/data/restore_drill_test.dart
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/backup/backup_crypto.dart';
import 'package:gold_shop_app/data/backup/shop_restore.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart';

import 'pg_server.dart';

const _oldOwner = '99999999-0000-0000-0000-0000000000a1';
const _oldSeller = '99999999-0000-0000-0000-0000000000c1';
const _gone = '99999999-0000-0000-0000-0000000000ff';
final _jpg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 1, 2, 3]);

/// A shop after a year of work: every kind of record, awkward numbers, deleted
/// and returned ones, sellers who left.
void _fill(FakeBackend f) {
  final r = Random(7);
  double n(num max, [int digits = 2]) => double.parse((r.nextDouble() * max + .01).toStringAsFixed(digits));
  DateTime at() => DateTime.utc(2026, 1 + r.nextInt(12), 1 + r.nextInt(28), r.nextInt(24), r.nextInt(60), r.nextInt(60), r.nextInt(1000), r.nextInt(1000));
  String day(DateTime d) => d.toIso8601String().substring(0, 10);
  T one<T>(List<T> l) => l[r.nextInt(l.length)];
  const karats = [24, 22, 21, 18, 14], people = [_oldOwner, _oldSeller, _gone];
  String iso(DateTime d) => d.toIso8601String();

  final customers = [for (var i = 0; i < 60; i++) newId()];
  for (final (i, id) in customers.indexed) {
    f.customersT[id] = Customer.fromRow({'id': id, 'name': "زبون 'رقم' $i \\ \"x\" 💍", 'phone': '05$i', 'notes': i.isEven ? '' : 'سطر\nثانٍ', 'created_at': iso(at())});
  }
  final sales = <String>[];
  for (var i = 0; i < 500; i++) {
    final id = newId(), d = at();
    sales.add(id);
    f.salesT[id] = Sale.fromRow({
      'id': id, 'date': day(d), 'karat': one(karats), 'price': n(130, 4), 'weight': n(60, 3), 'received_usd': n(5000, 9) / 3, 'fee': n(.3, 4), 'note': i % 5 == 0 ? 'خاتم $i' : '',
      'customer_id': i % 3 == 0 ? one(customers) : null, 'debt_usd': i % 3 == 0 ? n(400) : 0, 'created_by': one(people), 'created_at': iso(d),
      'updated_at': i % 4 == 0 ? iso(at()) : null, 'deleted_at': i % 17 == 0 ? iso(at()) : null, 'returned_at': i % 13 == 0 ? iso(at()) : null, 'exchange_id': i % 29 == 0 ? newId() : null,
    }, [
      for (var k = 0; k < i % 4; k++)
        one([
          {'method': 'cash', 'currency': 'SAR', 'amount': n(9000), 'rate': 3.75, 'is_change': false},
          {'method': one(['mada', 'visa', 'mastercard', 'amex', 'tamara', 'tabby']), 'currency': 'SAR', 'amount': n(9000), 'rate': 3.75, 'is_change': false},
          {'method': 'cash', 'currency': 'USD', 'amount': n(900), 'rate': null, 'is_change': false},
          {'method': 'cash', 'currency': 'SAR', 'amount': n(50), 'rate': 3.75, 'is_change': true},
        ]),
    ]);
  }
  for (var i = 0; i < 120; i++) {
    final p = newId(), d = at();
    f.purchasesT[p] = Purchase.fromRow({'id': p, 'date': day(d), 'karat': one(karats), 'price': n(120, 4), 'weight': n(80, 3), 'total': n(9000, 7) / 7, 'note': '', 'customer_id': i.isEven ? one(customers) : null,
      'exchange_id': null, 'created_by': one(people), 'created_at': iso(d), 'updated_at': null, 'deleted_at': i % 11 == 0 ? iso(at()) : null});
    final e = newId();
    f.expensesT[e] = Expense.fromRow({'id': e, 'date': day(d), 'category': one(['إيجار', 'رواتب']), 'amount_usd': n(900, 6), 'note': 'x', 'created_at': iso(d)});
    final c = newId(), debt = newId(), cust = one(customers);
    f.customerDebtsT[debt] = CustomerDebt.fromRow({'id': debt, 'customer_id': cust, 'date': day(d), 'amount_usd': n(700, 5), 'note': '', 'created_at': iso(d)});
    f.debtPaymentsT[c] = DebtPayment.fromRow({'id': c, 'customer_id': cust, 'sale_id': i.isEven ? one(sales) : null, 'debt_id': i.isEven ? null : debt, 'amount_usd': n(100, 6), 'method': one(['cash', 'mada']),
      'currency': 'SAR', 'amount': n(375), 'rate': 3.75, 'paid_at': iso(at()), 'note': ''});
    final s = ScrapPurchase.create(date: day(d), karat: one(karats), goldPrice: 100 + n(30), mode: one(ScrapDiscount.values), discount: n(5), weight: n(20), customerId: i.isOdd ? one(customers) : null);
    f.scrapT[s.id] = ScrapPurchase.fromRow({...s.toJson(), 'created_by': one(people), 'created_at': iso(d)});
  }
  for (var i = 0; i < 40; i++) {
    final id = newId(), d = DateTime.utc(2026, 1, 1).add(Duration(days: i));
    f.closesT[id] = CashClose.fromRow({'id': id, 'date': day(d), 'expected': {'sar_cash': n(900)}, 'counted': {'sar_cash': n(900), 'mada': 3.5}, 'note': '', 'closed_by': one(people), 'created_at': iso(d)});
    final w = Workshop.create(name: 'ورشة $i', number: '$i', lossRate: n(2), wageRate: n(3), wageUnit: one(WageUnit.values), wageBasis: one(WageBasis.values), paidAtPickup: i.isEven);
    f.workshopsT[w.id] = Workshop.fromRow({...w.toJson(), 'created_at': iso(d), 'deleted_at': i % 9 == 0 ? iso(at()) : null});
    for (final k in MoveKind.values) {
      final m = WorkshopMove.create(workshopId: w.id, date: day(d), kind: k, karat: 21, weight: n(30), loss: n(1), wage: n(9), amount: n(9), lossRate: 1.5, wageRate: 2, wageBasis: one(WageBasis.values));
      f.workshopMovesT[m.id] = WorkshopMove.fromRow({...m.toJson(), 'created_by': one(people), 'created_at': iso(at())});
    }
    final o = ShopOrder.create(kind: one(OrderKind.values), date: day(d), title: 'طلب', customerId: one(customers), karat: 18, weight: n(9), deposit: n(50), price: n(500), dueDate: day(d), workshopId: w.id);
    f.ordersT[o.id] = ShopOrder.fromRow({...o.toJson(), 'created_by': one(people), 'created_at': iso(d)});
    final x = newId();
    f.drafts.draftsT[x] = DraftRow.fromRow({'id': x, 'saved_at': iso(d), 'data': {'weight': '3', 'lines': [1, 2.5, null]}, 'created_by': one(people)});
  }
  for (var i = 0; i < 300; i++) {
    final id = newId();
    f.pieces.piecesT[id] = ShopPiece.fromRow({'id': id, 'number': 1001 + i, 'name': 'قطعة ${i % 40}', 'category': one(PieceCategory.values).name, 'karat': one(karats), 'weight': n(40, 3), 'making_usd': n(9, 6), 'barcode': i % 4 == 0 ? '62812345$i' : null,
      'photo_path': i % 3 == 0 ? '$id/a.jpg' : null, 'sale_id': i % 10 == 0 ? sales[i] : null, 'created_at': iso(at()), 'deleted_at': null});
  }
  final main = newId(), second = newId(), rows = f.branches!.rows;
  void row(String t, Map<String, Object?> r) => rows[t]![BranchStore.keyOf(t, r)] = r;
  row('branches', {'id': main, 'name': "فرع 'العليا'", 'main': true, 'created_by': _oldOwner, 'created_at': iso(at())});
  row('branches', {'id': second, 'name': 'فرع الملز', 'main': false, 'created_by': _oldOwner, 'created_at': iso(at())});
  for (final id in [...sales.take(90), ...customers.take(9), ...f.pieces.piecesT.keys.take(20)]) {
    row('branch_of', {'id': id, 'branch_id': second});
  }
  row('branch_stock', {'id': newId(), 'branch_id': second, 'karat': 21, 'grams': 77.125, 'weighed': -.3});
  row('opening_edits', {'id': newId(), 'branch_id': second, 'karat': 21, 'grams': 77.125, 'created_by': _oldSeller, 'created_at': iso(at())});
  row('transfers', {'id': newId(), 'from_branch': main, 'to_branch': second, 'pieces': f.pieces.piecesT.keys.take(3).toList(), 'grams': [[21, 14.5]], 'created_by': _oldOwner, 'created_at': iso(at()), 'received_by': _gone, 'received_at': iso(at())});
  f.branches!.rebuild();
  f.openingT..[21] = 1234.567..[18] = .5;
  f.settingsV = f.settingsV.withDisplayCurrency(DisplayCurrency.sar).copyWith(expenseCategories: const ['إيجار', "x'y"]);
  f.membersT
    ..['m1'] = const Member(id: 'm1', email: 'Owner@shop.co', role: Role.owner, userId: _oldOwner)
    ..['m2'] = const Member(id: 'm2', email: 'seller@shop.co', role: Role.sales, userId: _oldSeller);
}

/// What the shop holds, by id, with the old server's people in the new one's ids.
Map<String, Object?> _facts(Map<String, Object?> snap) {
  Object? tidy(Object? v) => switch (v) {
    _oldOwner => drillOwner,
    _oldSeller => drillSeller,
    final int x => x.toDouble(),
    final Map m => {
      for (final k in m.keys.toList()..sort())
        // The server never kept the order of a sale's payment lines.
        if (m[k] != null && k != 'shop_id') '$k': '$k'.endsWith('_at') && m[k] is String ? DateTime.parse(m[k] as String).toUtc().toIso8601String() : k == 'payments' ? (([for (final x in m[k] as List) jsonEncode(tidy(x))])..sort()) : tidy(m[k]),
    },
    final List l => [for (final x in l) tidy(x)],
    _ => v,
  };
  return {
    for (final e in snap.entries)
      if (!const {'shop_id', 'members', 'snapshots'}.contains(e.key))
        e.key: e.value is List ? {for (final r in (e.value! as List).cast<Map>()) '${r['id']}': tidy(r)} : tidy(e.value),
  };
}

void main() {
  final noServer = Platform.environment['PGHOST'] == null ? 'no local Postgres' : null;

  test('copy → new server → the same shop', skip: noServer, () async {
    HomeShop.saudi = Terms.saudi = true;
    addTearDown(() => HomeShop.saudi = Terms.saudi = false);

    // The old shop and its encrypted copy.
    final old = await openShopApp(PgServer(), MemoryStore());
    _fill(old.local);
    final before = (jsonDecode(jsonEncode(old.snapshotJson())) as Map).cast<String, Object?>();
    final salt = randomBytes(16);
    final file = await sealBackup(data: before, shop: 'my_shop', at: DateTime(2026, 12, 24), salt: salt, recipients: {'owner': await passwordPublicKey('a good password', salt, iterations: 10)}, iterations: 10);

    // The new server, as the tool makes it.
    await makeServer();

    // The owner's app on it.
    final server = PgServer(), store = MemoryStore();
    final now = await openShopApp(server, store);
    await now.auth.restore();
    await now.engine.syncNow();
    final restore = now.data.restore!;
    expect(restore.available(), isTrue, reason: 'a new shop is offered the restore');

    final copy = await openBackup(file, 'a good password');
    expect(() => restore.run(OpenedBackup(shop: 'other', at: copy.at, data: copy.data)), throwsA(isA<DataException>().having((e) => e.code, 'code', 'other_shop')));
    // One picture is on this device.
    final piece = (copy.data['display_pieces']! as List).cast<Map>().firstWhere((p) => p['photo_path'] != null);
    await store.write('photo_${(piece['photo_path'] as String).replaceAll('/', '_')}', base64Encode(_jpg));

    await restore.run(copy);
    expect(now.queue.rejected, isEmpty);
    expect(now.queue.pending, 0);
    expect(_facts((jsonDecode(jsonEncode(now.snapshotJson())) as Map).cast()), _facts(before));
    expect(server.calls.where((r) => r.url.path.startsWith('/storage/')).map((r) => r.url.path).toSet(), {'/storage/v1/object/pieces/${now.shopId}/${piece['photo_path']}'});

    // Money and weight, added up by the server itself.
    double sum(String t, String k) => [for (final r in (before[t]! as List).cast<Map>()) (r[k] as num).toDouble()].fold(0, (a, b) => a + b);
    for (final (t, k) in [('sales', 'received_usd'), ('sales', 'weight'), ('sales', 'debt_usd'), ('purchases', 'total'), ('expenses', 'amount_usd'), ('debt_payments', 'amount_usd'), ('scrap_purchases', 'total'), ('workshop_moves', 'weight'), ('display_pieces', 'weight')]) {
      expect(double.parse(await sql('select sum($k) from public.$t;')), closeTo(sum(t, k), 1e-6), reason: '$t.$k');
    }

    // Not offered again, and refused if asked anyway.
    expect(restore.available(), isFalse);
    await expectLater(restore.run(copy), throwsA(isA<DataException>().having((e) => e.code, 'code', 'not_empty')));
    expect(await sql('select count(*) from public.sales;'), '500');
  });

  test('nothing in a copy is left out in silence', () {
    HomeShop.saudi = true;
    addTearDown(() => HomeShop.saudi = false);
    final keys = {'shop_id', 'members', 'snapshots', 'stock', 'settings', 'sales'};
    final b = File('lib/data/supabase/supabase_backend.dart').readAsStringSync();
    final body = b.substring(b.indexOf('Map<String, Object?> snapshotJson()'), b.indexOf('bool get holdsNothing'));
    final tables = {for (final m in RegExp(r"^\s+(?:if \(.*\) )?'(\w+)': \[", multiLine: true).allMatches(body)) m[1]!}.difference(keys);
    expect(tables, isNotEmpty);
    final copy = {for (final t in tables) t: [<String, Object?>{'id': 'x'}]};
    expect((restorePayload(copy)['rows']! as Map).keys.toSet().containsAll(tables), isTrue, reason: '$tables');
    // An older server refuses a table it does not know, so empty ones stay out.
    expect((restorePayload(const {})['rows']! as Map).keys, isNot(contains('price_targets')));
  });
}
