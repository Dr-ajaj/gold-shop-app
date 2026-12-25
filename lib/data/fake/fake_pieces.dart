import '../contracts.dart';
import '../pieces/piece_photos.dart';
import '../sync/feature_store.dart';
import 'fake_backend.dart';

/// «المعروضات»: in memory for the showcase account; the offline cache of a
/// real shop, where every change is also queued for the server.
class FakePieces implements PiecesRepository {
  FakePieces(this.b);
  final FakeBackend b;
  final Map<String, ShopPiece> piecesT = {};

  /// Where photos are kept; null = inside the piece itself (showcase, tests).
  PiecePhotos? photos;

  /// Not sold, or its sale was deleted / returned. A sale this device can't
  /// see (another employee's) still counts as sold.
  bool _available(ShopPiece p) {
    if (p.deletedAt != null) return false;
    if (p.saleId == null) return true;
    final s = b.salesT[p.saleId];
    return s != null && !s.counts;
  }

  /// Pieces not sold, newest number first.
  List<ShopPiece> get available => piecesT.values.where(_available).toList()..sort((x, y) => y.number.compareTo(x.number));

  int? _limit(String what) => b.features.limit(Features.displayPieces, what);

  @override
  String? get addBlocked {
    final max = _limit('pieces');
    return max != null && available.length >= max ? pieceLimitMessage('pieces', max) : null;
  }

  /// The shop's limits (v162), as the server checks them: only what a new
  /// piece, or a new category / name of an old one, would add.
  void _checkLimits(ShopPiece p, ShopPiece? old) {
    final others = available.where((x) => x.id != p.id).toList();
    Never full(String what, int max) => throw DataException('feature_limit', pieceLimitMessage(what, max));
    final pieces = _limit('pieces'), categories = _limit('categories'), designs = _limit('designs');
    if (old == null && pieces != null && others.length >= pieces) full('pieces', pieces);
    if (categories != null && old?.category != p.category) {
      final used = {for (final x in others) x.category};
      if (!used.contains(p.category) && used.length >= categories) full('categories', categories);
    }
    if (designs != null && old?.design != p.design) {
      final used = {for (final x in others) x.design};
      if (!used.contains(p.design) && used.length >= designs) full('designs', designs);
    }
  }

  @override
  Stream<List<ShopPiece>> watchAvailable() => b.hub.watch(_onDisplay);

  List<ShopPiece> _onDisplay() => b.role == null ? const <ShopPiece>[] : [for (final p in available) if (!(b.branches?.inTransit(p.id) ?? false) && (b.branches?.visible(p.id) ?? true)) p];

  @override
  Future<ShopPiece> save(ShopPiece p) async {
    b.require((r) => r.canEditStock);
    final old = piecesT[p.id];
    _checkLimits(p, old);
    if (old?.karat != p.karat) b.checkKarat(p.karat, p.id);
    final next = piecesT.values.fold(1000, (a, x) => x.number > a ? x.number : a) + 1;
    var x = p.copyWith(number: old?.number ?? next, saleId: () => old?.saleId, createdAt: old?.createdAt ?? b.clock.now());
    final store = photos, bytes = p.photo;
    String? added;
    if (store != null && bytes != null) {
      if (bytes.length > PiecePhotos.maxBytes) throw const DataException('invalid', 'حجم الصورة كبير. اختر صورة أصغر.');
      added = await store.add(x.id, bytes);
      x = x.copyWith(photo: () => null, photoPath: () => added);
    }
    piecesT[x.id] = x;
    b.wrote('display_pieces', 'upsert', x.toRow());
    if (added != null) b.wrote('display_pieces', 'photo', {'id': x.id, 'path': added});
    final gone = old?.photoPath;
    if (gone != null && gone != x.photoPath) b.wrote('display_pieces', 'photo_delete', {'id': x.id, 'path': gone});
    b.changed();
    return x;
  }

  @override
  Future<void> delete(String id) async {
    b.require((r) => r.canEditStock);
    final p = piecesT.remove(id);
    if (p == null) throw DataException.notFound;
    b.wrote('display_pieces', 'upsert', p.copyWith(photoPath: () => null, deletedAt: () => b.clock.now()).toRow());
    if (p.photoPath != null) b.wrote('display_pieces', 'photo_delete', {'id': id, 'path': p.photoPath});
    b.changed();
  }

  @override
  Future<void> markSold(String id, String saleId) async {
    b.require((r) => r.canAddSales);
    final p = piecesT[id];
    if (p == null) throw DataException.notFound;
    piecesT[id] = p.copyWith(saleId: () => saleId);
    b.wrote('display_pieces', 'piece_sold', {'id': id, 'sale_id': saleId});
    // The sale belongs to the branch the piece was in.
    b.branches?.assign(saleId, b.branches!.of(id));
    b.changed();
  }

  @override
  Future<bool> isGone(String code) async {
    final key = code.toUpperCase(), n = int.tryParse(code);
    final here = {for (final p in _onDisplay()) p.id};
    return piecesT.values.any((p) => p.deletedAt == null && !here.contains(p.id) && (p.barcode?.toUpperCase() == key || p.number == n));
  }

  /// Sample pieces with their photos (making charges in USD per gram).
  void seed() {
    const rows = <(String, PieceCategory, int, double, double, String)>[
      ('سوار مبروم', PieceCategory.bracelets, 21, 12.40, 6.5, 'bangle'),
      ('سوار بفصوص', PieceCategory.bracelets, 18, 9.75, 11, 'bracelet'),
      ('خاتم مشغول', PieceCategory.rings, 18, 3.20, 16, 'ring_wrought'),
      ('خاتم ناعم', PieceCategory.rings, 21, 2.85, 9, 'ring_soft'),
      ('محبس سادة', PieceCategory.bands, 21, 4.10, 6, 'band_plain'),
      ('محبس محفور', PieceCategory.bands, 18, 5.30, 8, 'band_grooved'),
      ('قرط دائري', PieceCategory.earrings, 21, 3.60, 9, 'earring_hoop'),
      ('قرط متدلٍّ', PieceCategory.earrings, 18, 4.45, 13, 'earring_drop'),
      ('عقد كلاسيكي', PieceCategory.necklaces, 21, 18.90, 8, 'necklace'),
      ('سلسلة رفيعة', PieceCategory.chains, 21, 5.25, 6.5, 'chain'),
      ('تعليقة قطرة', PieceCategory.pendants, 18, 2.10, 14, 'pendant'),
      ('طقم عروس', PieceCategory.sets, 21, 46.80, 9.5, 'set'),
      ('سبيكة 10 جرامات', PieceCategory.bars, 24, 10, 1.6, 'bar'),
    ];
    for (final (i, (name, cat, karat, weight, making, photo)) in rows.indexed) {
      final id = 'piece${i + 1}';
      piecesT[id] = ShopPiece(id: id, number: 1001 + i, name: name, category: cat, karat: karat, weight: weight, makingUsd: making, photoPath: 'assets/sample_pieces/$photo.jpg', createdAt: b.clock.now());
    }
  }
}
