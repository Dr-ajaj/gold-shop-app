/// A saved sale draft (table `sale_drafts`): [data] is the raw text of the
/// form, read and written by the sales screen only.
class DraftRow {
  const DraftRow({required this.id, required this.savedAt, required this.data, this.createdBy});

  final String id;
  final DateTime savedAt;
  final Map<String, Object?> data;
  final String? createdBy;

  /// `created_by` is filled by the server.
  Map<String, Object?> toRow() => {'id': id, 'saved_at': savedAt.toUtc().toIso8601String(), 'data': data};
  Map<String, Object?> toJson() => {...toRow(), 'created_by': createdBy};
  factory DraftRow.fromRow(Map<String, Object?> r) => DraftRow(
    id: r['id'] as String,
    savedAt: DateTime.parse(r['saved_at'] as String).toLocal(),
    data: (r['data'] as Map).cast<String, Object?>(),
    createdBy: r['created_by'] as String?,
  );
}
