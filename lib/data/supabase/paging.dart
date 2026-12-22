/// The API returns at most a fixed number of rows per request (Supabase
/// default: 1000) and drops the rest without an error, so every list is read
/// in pages. Pages follow the id (not an offset), so rows added or removed
/// between two requests are never repeated or skipped. [pageSize] stays under
/// the server cap: a short page is then the last one.
Future<List<Map<String, Object?>>> fetchAllRows(
  Future<List<Map<String, Object?>>> Function(String? afterId, int limit) page, {
  int pageSize = 500,
}) async {
  final all = <Map<String, Object?>>[];
  String? after;
  while (true) {
    final rows = await page(after, pageSize);
    all.addAll(rows);
    if (rows.length < pageSize) return all;
    after = rows.last['id'] as String;
  }
}
