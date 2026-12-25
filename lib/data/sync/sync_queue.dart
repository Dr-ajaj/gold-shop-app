import 'dart:convert';
import 'dart:io';

/// One queued write.
class SyncOp {
  SyncOp({required this.seq, required this.table, required this.kind, required this.row, this.user, this.attempts = 0, this.error});

  final int seq;
  final String table;

  /// `upsert` | `delete` | `sale` | `records` (several, all or nothing) |
  /// `customer_delete` | `upsert_pk` | `settings`.
  final String kind;
  final Map<String, Object?> row;

  /// Account that made the write: it is only ever sent under that account.
  /// Null on writes queued by builds that did not store it.
  String? user;
  int attempts;
  String? error;

  /// Ids of every row this write touches.
  Iterable<String> get ids sync* {
    if (row['id'] != null) yield '${row['id']}';
    for (final k in const ['sales', 'purchases', 'children']) {
      for (final r in (row[k] as List? ?? const [])) {
        yield '${(r as Map)['id']}';
      }
    }
  }

  Map<String, Object?> toJson() => {'seq': seq, 'table': table, 'kind': kind, 'row': row, 'user': ?user, 'attempts': attempts, 'error': error};
  factory SyncOp.fromJson(Map<String, Object?> j) => SyncOp(
    seq: (j['seq'] as num).toInt(),
    table: j['table'] as String,
    kind: j['kind'] as String,
    row: (j['row'] as Map).cast<String, Object?>(),
    user: j['user'] as String?,
    attempts: (j['attempts'] as num?)?.toInt() ?? 0,
    error: j['error'] as String?,
  );
}

/// Where the queue and cache live (file on device, memory in tests).
abstract interface class KeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

class MemoryStore implements KeyValueStore {
  final Map<String, String> data = {};
  @override
  Future<String?> read(String key) async => data[key];
  @override
  Future<void> write(String key, String value) async => data[key] = value;
}

/// Atomic file store: writes to `.tmp` then renames, so a crash never
/// leaves a half-written queue.
class FileStore implements KeyValueStore {
  FileStore(this.dir);
  final Directory dir;
  File _f(String k) => File('${dir.path}/$k.json');
  @override
  Future<String?> read(String key) async => await _f(key).exists() ? _f(key).readAsString() : null;
  @override
  Future<void> write(String key, String value) async {
    await dir.create(recursive: true);
    final tmp = File('${_f(key).path}.tmp');
    await tmp.writeAsString(value, flush: true);
    await tmp.rename(_f(key).path);
  }
}

/// Durable FIFO of writes. An op leaves the queue only after the server
/// accepted it; rejected ops (e.g. RLS) are parked in [rejected], never dropped.
class SyncQueue {
  SyncQueue(this.store);
  final KeyValueStore store;
  final List<SyncOp> ops = [];
  final List<SyncOp> rejected = [];
  int _seq = 0;

  /// The signed-in account. Writes of another account on the same device wait
  /// here, untouched, until that account signs in again.
  String? user;

  bool _mine(SyncOp o) => o.user == null || o.user == user;

  /// The signed-in account's own writes.
  Iterable<SyncOp> get mine => ops.where(_mine);

  Future<void> load() async {
    final raw = await store.read('sync_queue');
    if (raw == null) return;
    final j = (jsonDecode(raw) as Map).cast<String, Object?>();
    ops
      ..clear()
      ..addAll([for (final o in j['ops'] as List) SyncOp.fromJson((o as Map).cast())]);
    rejected
      ..clear()
      ..addAll([for (final o in (j['rejected'] as List? ?? const [])) SyncOp.fromJson((o as Map).cast())]);
    _seq = (j['seq'] as num?)?.toInt() ?? ops.fold(0, (a, o) => o.seq > a ? o.seq : a);
  }

  Future<void> _save() => store.write(
    'sync_queue',
    jsonEncode({'seq': _seq, 'ops': [for (final o in ops) o.toJson()], 'rejected': [for (final o in rejected) o.toJson()]}),
  );

  int get pending => mine.length;

  /// Writes queued before accounts were stored belong to [id], who was signed
  /// in when they were made.
  void claim(String id) {
    for (final o in ops) {
      o.user ??= id;
    }
  }

  Future<SyncOp> enqueue(String table, String kind, Map<String, Object?> row) async {
    final op = SyncOp(seq: ++_seq, table: table, kind: kind, row: row, user: user);
    ops.add(op);
    await _save();
    return op;
  }

  /// The server accepted a write of sale [id]: later queued edits of it were
  /// made on top of that one, so they now start from [base].
  void rebase(String id, String base) {
    for (final o in ops) {
      if (o.kind == 'sale' && o.row['id'] == id && o.row['base'] != null) o.row['base'] = base;
    }
  }

  /// Sends the signed-in account's ops in order with [send]. Stops at the
  /// first network failure (keeps order); [isRejection] errors are parked and
  /// skipped.
  Future<int> flush(Future<void> Function(SyncOp op) send, {bool Function(Object e, SyncOp op)? isRejection}) async {
    var done = 0;
    while (true) {
      final op = mine.firstOrNull;
      if (op == null) return done;
      try {
        await send(op);
        ops.remove(op);
        done++;
        await _save();
      } catch (e) {
        op.attempts++;
        op.error = '$e';
        if (isRejection?.call(e, op) ?? false) {
          ops.remove(op);
          rejected.add(op);
          await _save();
          continue;
        }
        await _save();
        rethrow;
      }
    }
  }
}
