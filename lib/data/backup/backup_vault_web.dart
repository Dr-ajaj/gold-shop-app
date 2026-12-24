import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'backup_vault_base.dart';

const _store = 'copies';

/// The browser: one IndexedDB database per shop. Asks the browser to keep it
/// (`storage.persist`); it may still be cleared by the user or the browser.
Future<BackupVault> openDeviceVault(String shopId) async {
  final open = web.window.indexedDB.open('gold-backups-$shopId', 1);
  open.onupgradeneeded = ((web.Event _) {
    (open.result as web.IDBDatabase).createObjectStore(_store);
  }).toJS;
  final db = await _done(open) as web.IDBDatabase;
  try {
    await web.window.navigator.storage.persist().toDart;
  } catch (_) {}
  return IndexedDbVault(db);
}

Future<JSAny?> _done(web.IDBRequest r) {
  final c = Completer<JSAny?>();
  r.onsuccess = ((web.Event _) => c.complete(r.result)).toJS;
  r.onerror = ((web.Event _) => c.completeError(StateError('indexedDB: ${r.error?.message}'))).toJS;
  return c.future;
}

class IndexedDbVault implements BackupVault {
  IndexedDbVault(this.db);
  final web.IDBDatabase db;
  web.IDBObjectStore _os(String mode) => db.transaction(_store.toJS, mode).objectStore(_store);

  @override
  Future<List<String>> names() async {
    final r = await _done(_os('readonly').getAllKeys()) as JSArray<JSAny?>;
    return [for (final k in r.toDart) (k as JSString).toDart];
  }

  @override
  Future<String?> read(String name) async => (await _done(_os('readonly').get(name.toJS)) as JSString?)?.toDart;

  /// Waits for the transaction to commit, not just for the request.
  Future<void> _commit(void Function(web.IDBObjectStore os) f) {
    final t = db.transaction(_store.toJS, 'readwrite');
    final c = Completer<void>();
    t.oncomplete = ((web.Event _) => c.complete()).toJS;
    t.onerror = ((web.Event _) => c.completeError(StateError('indexedDB write failed'))).toJS;
    t.onabort = ((web.Event _) => c.completeError(StateError('indexedDB write aborted'))).toJS;
    f(t.objectStore(_store));
    return c.future;
  }

  @override
  Future<void> write(String name, String value) => _commit((os) => os.put(value.toJS, name.toJS));
  @override
  Future<void> delete(String name) => _commit((os) => os.delete(name.toJS));
}
