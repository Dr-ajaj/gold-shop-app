import 'package:gold_core/gold_core.dart' show tr;
import 'dart:typed_data';

import 'common.dart';

/// Kinds of ready pieces shown in «المعروضات».
enum PieceCategory {
  bracelets('أساور', 'سوار'),
  rings('خواتم', 'خاتم'),
  bands('محابس', 'محبس'),
  necklaces('عقود', 'عقد'),
  sets('أطقم', 'طقم'),
  earrings('أقراط', 'قرط'),
  chains('سلاسل', 'سلسلة'),
  pendants('تعليقات', 'تعليقة'),
  bars('سبائك', 'سبيكة');

  static PieceCategory fromName(String? n) => values.firstWhere((c) => c.name == n, orElse: () => rings);

  const PieceCategory(this._labelAr, this._singularAr);
  final String _labelAr;
  String get labelAr => tr(_labelAr);
  final String _singularAr;
  String get singularAr => tr(_singularAr);
}

/// One physical piece on display in the shop.
///
/// It has no stored price: the price follows the gold price of the moment
/// (see `pieceTotalUsd`), only the making charge belongs to the piece.
class ShopPiece {
  const ShopPiece({
    required this.id,
    required this.number,
    required this.name,
    required this.category,
    required this.karat,
    required this.weight,
    this.makingUsd = 0,
    this.barcode,
    this.photo,
    this.photoPath,
    this.saleId,
    this.createdAt,
    this.deletedAt,
  });

  final String id;

  /// Short number on the piece's label, unique in the shop.
  final int number;
  final String name;
  final PieceCategory category;
  final int karat;

  /// Grams.
  final double weight;

  /// Making charge (المصنعية), USD per gram.
  final double makingUsd;

  /// Code on the piece's own tag (the supplier's or the shop's), as read;
  /// null = none. Several pieces of one model may share it.
  final String? barcode;

  /// Encoded image (JPEG / PNG): just picked, or kept in memory (showcase).
  /// A saved piece of a real shop has [photoPath] instead. Neither = the
  /// category's drawing.
  final Uint8List? photo;

  /// The saved photo: `<piece id>/<file>` in the server's «pieces» store.
  final String? photoPath;

  /// Sale that took the piece; it is available again when that sale is
  /// deleted or returned.
  final String? saleId;
  final DateTime? createdAt;
  final DateTime? deletedAt;

  /// Pieces of the same category and name are one design («شكل»); the server
  /// counts them the same way (`private.piece_design`).
  String get design => '${category.name}/${name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase()}';

  ShopPiece copyWith({
    int? number,
    String? name,
    PieceCategory? category,
    int? karat,
    double? weight,
    double? makingUsd,
    String? Function()? barcode,
    Uint8List? Function()? photo,
    String? Function()? photoPath,
    String? Function()? saleId,
    DateTime? createdAt,
    DateTime? Function()? deletedAt,
  }) => ShopPiece(
    id: id,
    number: number ?? this.number,
    name: name ?? this.name,
    category: category ?? this.category,
    karat: karat ?? this.karat,
    weight: weight ?? this.weight,
    makingUsd: makingUsd ?? this.makingUsd,
    barcode: barcode != null ? barcode() : this.barcode,
    photo: photo != null ? photo() : this.photo,
    photoPath: photoPath != null ? photoPath() : this.photoPath,
    saleId: saleId != null ? saleId() : this.saleId,
    createdAt: createdAt ?? this.createdAt,
    deletedAt: deletedAt != null ? deletedAt() : this.deletedAt,
  );

  /// Row of `display_pieces`. The sale is set by the server alone
  /// (`mark_piece_sold`), so it is not sent.
  Map<String, Object?> toRow() => {
    'id': id,
    'number': number,
    'name': name,
    'category': category.name,
    'karat': karat,
    'weight': weight,
    'making_usd': makingUsd,
    'barcode': barcode,
    'photo_path': photoPath,
    'deleted_at': deletedAt?.toUtc().toIso8601String(),
  };

  /// Device cache (never the picture itself).
  Map<String, Object?> toJson() => {...toRow(), 'sale_id': saleId, 'created_at': createdAt?.toUtc().toIso8601String()};

  factory ShopPiece.fromRow(Map<String, Object?> r) => ShopPiece(
    id: r['id'] as String,
    number: (r['number'] as num?)?.toInt() ?? 0,
    name: (r['name'] as String?) ?? '',
    category: PieceCategory.fromName(r['category'] as String?),
    karat: (r['karat'] as num).toInt(),
    weight: numOr0(r['weight']),
    makingUsd: numOr0(r['making_usd']),
    barcode: r['barcode'] as String?,
    photoPath: r['photo_path'] as String?,
    saleId: r['sale_id'] as String?,
    createdAt: DateTime.tryParse('${r['created_at']}')?.toLocal(),
    deletedAt: DateTime.tryParse('${r['deleted_at']}')?.toLocal(),
  );
}
