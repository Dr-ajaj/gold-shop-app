import '../contracts.dart';
import 'fake_backend.dart';

/// In-memory «المعروضات» of the showcase account.
class FakePieces implements PiecesRepository {
  FakePieces(this.b);
  final FakeBackend b;
  final Map<String, ShopPiece> piecesT = {};

  bool _available(ShopPiece p) => !(b.salesT[p.saleId]?.counts ?? false);

  /// Pieces not sold, newest number first.
  List<ShopPiece> get available => piecesT.values.where(_available).toList()..sort((x, y) => y.number.compareTo(x.number));

  @override
  Stream<List<ShopPiece>> watchAvailable() => b.hub.watch(() => b.role == null ? const <ShopPiece>[] : [for (final p in available) if (!(b.branches?.inTransit(p.id) ?? false) && (b.branches?.visible(p.id) ?? true)) p]);

  @override
  Future<ShopPiece> save(ShopPiece p) async {
    b.require((r) => r.canEditStock);
    final old = piecesT[p.id];
    final next = piecesT.values.fold(1000, (a, x) => x.number > a ? x.number : a) + 1;
    final x = p.copyWith(number: old?.number ?? next, createdAt: old?.createdAt ?? b.clock.now());
    piecesT[x.id] = x;
    b.changed();
    return x;
  }

  @override
  Future<void> delete(String id) async {
    b.require((r) => r.canEditStock);
    if (piecesT.remove(id) == null) throw DataException.notFound;
    b.changed();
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
