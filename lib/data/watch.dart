import 'dart:async';

/// A change signal that turns a synchronous read into a "current value, then
/// every change" stream (used by the fake backend and the local cache).
class ChangeHub {
  final _changes = StreamController<void>.broadcast(sync: true);

  void notify() => _changes.add(null);

  /// Emits [read]() on listen and after every [notify]; skips nothing.
  Stream<R> watch<R>(R Function() read) {
    StreamSubscription<void>? sub;
    late final StreamController<R> c;
    c = StreamController<R>(
      onListen: () {
        c.add(read());
        sub = _changes.stream.listen((_) {
          if (!c.isClosed) c.add(read());
        });
      },
      onCancel: () => sub?.cancel(),
    );
    return c.stream;
  }

  Future<void> dispose() => _changes.close();
}
