import '../contracts.dart';
import 'fake_backend.dart';

/// Saved «المسودات»: the offline cache of a real shop.
class FakeDrafts implements SaleDraftsRepository {
  FakeDrafts(this.b);
  final FakeBackend b;
  final Map<String, DraftRow> draftsT = {};

  @override
  Stream<List<DraftRow>> watchDrafts() => b.hub.watch(() {
    final role = b.role;
    if (role == null || !role.canAddSales) return const <DraftRow>[];
    final me = b.auth.current.user?.id;
    return [for (final d in draftsT.values) if (role.canSeeAllSales || d.createdBy == me) d]
      ..sort((x, y) => y.savedAt.compareTo(x.savedAt));
  });

  @override
  Future<void> save(DraftRow d) async {
    b.require((r) => r.canAddSales);
    draftsT[d.id] = DraftRow(id: d.id, savedAt: d.savedAt, data: d.data, createdBy: draftsT[d.id]?.createdBy ?? b.auth.current.user?.id);
    b.wrote('sale_drafts', 'upsert', d.toRow());
    b.changed();
  }

  @override
  Future<void> delete(String id) async {
    b.require((r) => r.canAddSales);
    if (draftsT.remove(id) == null) return;
    b.wrote('sale_drafts', 'delete', {'id': id});
    b.changed();
  }
}
