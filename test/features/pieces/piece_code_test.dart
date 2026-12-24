import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/contracts.dart';
import 'package:gold_shop_app/features/pieces/piece_code.dart';

ShopPiece _p(String id, int number, [String? barcode]) =>
    ShopPiece(id: id, number: number, name: id, category: PieceCategory.rings, karat: 21, weight: 3, barcode: barcode);

void main() {
  final all = [_p('a', 1001), _p('b', 1002, 'AB-77'), _p('c', 1003, '1001'), _p('d', 1004, 'MODEL9'), _p('e', 1005, 'model9')];
  String? found(String code) => switch (findByCode(code, all)) {
    CodeFound(:final piece) => piece.id,
    _ => null,
  };

  group('findByCode', () {
    test('the tag code wins over the shop number', () => expect(found('1001'), 'c'));
    test('the shop number, with zeros or Arabic digits', () {
      expect(found('1002'), 'b');
      expect(found('0001004'), 'd');
      expect(found('١٠٠٥'), 'e');
    });
    test('letters in any case, with the reader prefix and line end', () {
      expect(found('ab-77'), 'b');
      expect(found(']C0AB-77\r\n'), 'b');
    });
    test('a model on several pieces asks', () {
      final r = findByCode('Model9', all);
      expect(r, isA<CodeSeveral>());
      expect([for (final p in (r as CodeSeveral).pieces) p.id], ['d', 'e']);
    });
    test('an unknown number fills nothing', () {
      final r = findByCode('6281234001240', all) as CodeUnknown;
      expect(r.code, '6281234001240');
      expect(r.data, isNull);
    });
    test('empty and oversized reads', () {
      expect((findByCode(' \n', all) as CodeUnknown).code, '');
      expect(cleanCode('9' * 513), '');
    });
  });

  group('readTagData', () {
    void has(String raw, {double? w, int? k, String? name}) {
      final d = readTagData(raw);
      expect((d?.weight, d?.karat, d?.name), (w, k, name), reason: raw);
    }

    test('named parts', () {
      has('Item: RING-22K-1001, Weight: 10.5g, Purity: 22K, Price: AED 2,200', w: 10.5, k: 22, name: 'RING-22K-1001');
      has('الوزن: ١٢٫٤٠ جم؛ العيار: ٢١', w: 12.4, k: 21);
      has('الوزن: 12.40 جم\nالعيار: 875', w: 12.4, k: 21);
      has('{"gross_weight": 5.1, "net_weight": 4.8, "karat": "18K"}', w: 4.8, k: 18);
      has('https://tag.example/p?id=9&wt=3.25&purity=750', w: 3.25, k: 18);
    });
    test('GS1 net weight', () {
      has(']d2010628123400001331050012402112345', w: 12.4);
      has('\x1d0106281234000013\x1d21SER1\x1d3103000012', w: 12);
      has('(01)06281234000013(3105)001240(21)99', w: 12.4);
    });
    test('nothing certain, nothing filled', () {
      for (final raw in ['3105001240', '6281234001240', 'gross weight: 5.1', 'karat: 19', 'weight: 3 oz', '{broken', 'https://x.example/?w=%zz', 'https://x.example/abc', '']) {
        expect(readTagData(raw), isNull, reason: raw);
      }
    });
  });

  group('ReaderKeys', () {
    Duration ms(int t) => Duration(milliseconds: t);
    String? type(String s, int gap, {ReaderKeys? keys, int from = 0}) {
      final r = keys ?? ReaderKeys();
      var t = from;
      for (final c in s.split('')) {
        r.char(c, ms(t));
        t += gap;
      }
      return r.end(ms(t));
    }

    test('a reader is fast, a person is not', () {
      expect(type('AB-1003', 8), 'AB-1003');
      expect(type('1003', 180), isNull);
      expect(type('12', 5), isNull);
    });
    test('keys typed just before a read are not part of it', () {
      final r = ReaderKeys()..char('5', ms(0));
      expect(type('1003', 10, keys: r, from: 400), '1003');
      expect(type('1004', 10, keys: r, from: 900), '1004');
    });
  });
}
