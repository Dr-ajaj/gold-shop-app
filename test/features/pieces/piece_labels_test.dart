import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/export/export_assets.dart';
import 'package:gold_shop_app/features/pieces/piece_code.dart';
import 'package:gold_shop_app/features/pieces/piece_labels.dart';

void main() {
  ByteData font(String w) => ByteData.sublistView(File('assets/fonts/IBMPlexSansArabic-$w.ttf').readAsBytesSync());
  final assets = ExportAssets(regular: font('Regular'), medium: font('Medium'), bold: font('Bold'), naskh: font('Regular'));
  ShopPiece piece(int n, {String? code}) => ShopPiece(id: 'p$n', number: n, name: 'عقد كلاسيكي', category: PieceCategory.necklaces, karat: 21, weight: 18.9, barcode: code);

  test('the printed code finds its own piece when read', () {
    final all = [piece(1003), piece(1004, code: '1003'), piece(1005, code: 'AB-77')];
    for (final p in all.skip(1)) {
      expect((findByCode(labelCode(p), all) as CodeFound).piece.id, p.id);
    }
    expect((findByCode(labelCode(piece(1006)), [piece(1006)]) as CodeFound).piece.number, 1006);
  });

  for (final size in LabelSize.values) {
    for (final qr in [true, false]) {
      test('${size.name} ${qr ? 'qr' : 'barcode'}: a page per label on a roll, 27 on a sheet', () async {
        final pdf = await labelsPdf([for (var i = 0; i < 28; i++) piece(1001 + i)], size, shopName: 'المحل الأول', qr: qr, assets: assets);
        expect(RegExp(r'/Type ?/Page\b').allMatches(String.fromCharCodes(pdf)).length, size == LabelSize.a4 ? 2 : 28);
        final out = Platform.environment['PREVIEW_DIR'];
        if (out != null) File('$out/${size.name}_$qr.pdf').writeAsBytesSync(pdf);
      });
    }
  }
}
