import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/fake/fake_backend.dart';
import 'package:gold_shop_app/data/pieces/piece_photos.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart';

/// «المعروضات» of a real shop: what each change queues for the server.
void main() {
  test('a piece with a picture is queued, kept and filled back', () async {
    final b = FakeBackend(seed: false, showcase: true, signedInAs: Role.owner);
    final store = MemoryStore();
    b.pieces.photos = PiecePhotos(store: store);
    final sent = <String>[];
    b.writeHook = (t, k, r) => sent.add('$t.$k');

    final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3]);
    final saved = await b.pieces.save(ShopPiece(id: 'p1', number: 0, name: 'خاتم', category: PieceCategory.rings, karat: 21, weight: 3, photo: png));
    expect(sent, ['display_pieces.photo', 'display_pieces.upsert']);
    expect(saved.photoPath, startsWith('p1/'));

    // A change of the name sends no picture again.
    sent.clear();
    await b.pieces.save(saved.copyWith(name: 'خاتم ناعم'));
    expect(sent, ['display_pieces.upsert']);

    // A row from the server carries no picture; it comes from the device.
    b.pieces.piecesT['p1'] = ShopPiece.fromRow(b.pieces.piecesT['p1']!.toJson());
    expect(b.pieces.piecesT['p1']!.photo, isNull);
    await b.pieces.loadPhotos();
    expect(b.pieces.piecesT['p1']!.photo, png);

    sent.clear();
    await b.pieces.delete('p1');
    expect(sent, ['display_pieces.delete', 'display_pieces.photo_delete']);
  });
}
