import '../contracts.dart';
import '../pieces/piece_photos.dart';
import 'fake_backend.dart';

/// «المعروضات»: in memory for the showcase account; the offline cache of a real
/// shop, where every change is also queued for the server.
class FakePieces implements PiecesRepository {
  FakePieces(this.b);
  final FakeBackend b;
  final Map<String, ShopPiece> piecesT = {};

  /// Where a real shop's pictures are kept; null = inside the piece itself.
  PiecePhotos? photos;

  /// Not sold, or its sale was deleted / returned. A sale this device can't see
  /// (another employee's, or another day's) still counts as sold.
  bool _available(ShopPiece p) {
    if (p.saleId == null) return true;
    final s = b.salesT[p.saleId];
    return photos == null ? !(s?.counts ?? false) : s != null && !s.counts;
  }

  /// Pieces not sold, newest number first.
  List<ShopPiece> get available => piecesT.values.where(_available).toList()..sort((x, y) => y.number.compareTo(x.number));

  @override
  Stream<List<ShopPiece>> watchAvailable() => b.hub.watch(() => b.role == null ? const <ShopPiece>[] : [for (final p in available) if (!(b.branches?.inTransit(p.id) ?? false) && (b.branches?.visible(p.id) ?? true)) p]);

  @override
  Future<ShopPiece> save(ShopPiece p) async {
    b.require((r) => r.canEditStock);
    final old = piecesT[p.id];
    final next = piecesT.values.fold(1000, (a, x) => x.number > a ? x.number : a) + 1;
    var x = p.copyWith(number: old?.number ?? next, saleId: () => old?.saleId, createdAt: old?.createdAt ?? b.clock.now());
    final store = photos, bytes = p.photo;
    if (store != null) {
      var path = old?.photoPath;
      if (bytes != null && !identical(bytes, old?.photo)) {
        path = await store.add(x.id, bytes);
        b.wrote('display_pieces', 'photo', {'id': x.id, 'path': path});
      } else if (bytes == null && old?.photo != null) {
        path = null;
      }
      if (old?.photoPath != null && old!.photoPath != path) b.wrote('display_pieces', 'photo_delete', {'id': x.id, 'path': old.photoPath});
      x = x.copyWith(photoPath: () => path);
    }
    piecesT[x.id] = x;
    b.changed();
    b.wrote('display_pieces', 'upsert', x.toRow());
    return x;
  }

  @override
  Future<void> delete(String id) async {
    b.require((r) => r.canEditStock);
    final old = piecesT.remove(id);
    if (old == null) throw DataException.notFound;
    b.changed();
    b.wrote('display_pieces', 'delete', {'id': id});
    if (old.photoPath != null) b.wrote('display_pieces', 'photo_delete', {'id': id, 'path': old.photoPath});
  }

  @override
  Future<void> markSold(String id, String saleId) async {
    b.require((r) => r.canAddSales);
    final p = piecesT[id];
    if (p == null) throw DataException.notFound;
    piecesT[id] = p.copyWith(saleId: () => saleId);
    // The sale belongs to the branch the piece was in.
    b.branches?.assign(saleId, b.branches!.of(id));
    b.changed();
    b.wrote('display_pieces', 'piece_sold', {'id': id, 'sale': saleId});
  }

  /// Fills in the pictures of rows that came without them (the device's copy,
  /// else the server's), then tells the screens.
  Future<void> loadPhotos() async {
    final store = photos;
    if (store == null) return;
    var found = false;
    for (final p in [...piecesT.values]) {
      if (p.photo != null || p.photoPath == null) continue;
      final bytes = await store.read(p.photoPath!);
      final now = piecesT[p.id];
      if (bytes == null || now == null || now.photo != null || now.photoPath != p.photoPath) continue;
      piecesT[p.id] = now.copyWith(photo: () => bytes);
      found = true;
    }
    if (found) b.changed();
  }

  /// Sample pieces (making charges in USD per gram).
  void seed() {
    const rows = <(String, PieceCategory, int, double, double)>[
      ('سوار مبروم', PieceCategory.bracelets, 21, 12.40, 6.5),
      ('سوار بفصوص', PieceCategory.bracelets, 18, 9.75, 11),
      ('خاتم سوليتير', PieceCategory.rings, 18, 3.20, 16),
      ('خاتم ناعم', PieceCategory.rings, 21, 2.85, 9),
      ('محبس سادة', PieceCategory.bands, 21, 4.10, 6),
      ('محبس محفور', PieceCategory.bands, 18, 5.30, 8),
      ('قرط دائري', PieceCategory.earrings, 21, 3.60, 9),
      ('قرط متدلٍّ', PieceCategory.earrings, 18, 4.45, 13),
      ('عقد كلاسيكي', PieceCategory.necklaces, 21, 18.90, 8),
      ('سلسلة رفيعة', PieceCategory.chains, 21, 5.25, 6.5),
      ('تعليقة قلب', PieceCategory.pendants, 18, 2.10, 14),
      ('طقم عروس', PieceCategory.sets, 21, 46.80, 9.5),
      ('سبيكة 10 جرامات', PieceCategory.bars, 24, 10, 1.6),
    ];
    for (final (i, (name, cat, karat, weight, making)) in rows.indexed) {
      final id = 'piece${i + 1}';
      piecesT[id] = ShopPiece(id: id, number: 1001 + i, name: name, category: cat, karat: karat, weight: weight, makingUsd: making, createdAt: b.clock.now());
    }
  }
}
