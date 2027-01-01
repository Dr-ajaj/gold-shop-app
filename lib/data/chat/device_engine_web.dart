import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'mt_models.dart';
import 'on_device.dart';

/// [url] = the function that hands over the files (supabase/functions/mt).
MtEngine? deviceEngine(String url, Future<Map<String, String>> Function() headers) => WebMtEngine(url, headers);

/// web/mt/mt-worker.js, in a worker of its own: the page never waits for it.
class WebMtEngine implements MtEngine {
  WebMtEngine(this.url, this.headers);
  final String url;
  final Future<Map<String, String>> Function() headers;

  _Worker? _files, _engine;

  /// The file the running engine was started with.
  String? _pair;
  Timer? _idle;

  /// One translation at a time: an engine needs half a gigabyte of memory.
  Future<void> _turn = Future.value();

  static List<Object?> _list(List<MtFile> files) => [
    for (final f in files) {'role': f.role, 'path': f.path, 'size': f.size, 'sha': f.sha256},
  ];

  @override
  Future<Set<String>> have(List<MtFile> files) async {
    final r = await _ask({'cmd': 'have', 'files': _list(files)});
    return {for (final x in r! as List) '$x'};
  }

  @override
  Future<void> fetch(List<MtFile> files, void Function(int got) got) async {
    try {
      // Asked of the browser once: not to throw the files away by itself.
      unawaited(web.window.navigator.storage.persist().toDart.then((_) {}, onError: (_) {}));
    } catch (_) {
      // An older browser.
    }
    final Map<String, String> who;
    try {
      who = await headers();
    } catch (_) {
      throw const EngineFailure('network');
    }
    await _ask({'cmd': 'fetch', 'files': _list(files), 'url': url, 'headers': who}, got);
  }

  Future<Object?> _ask(Map<String, Object?> m, [void Function(int got)? got]) {
    if (_files?.dead ?? false) _files = null;
    return (_files ??= _Worker()).ask(m, got);
  }

  @override
  void cancelFetch() {
    _files?.end();
    _files = null;
  }

  @override
  Future<List<String>> run(List<MtFile> files, List<String> texts) {
    final mine = _turn.then((_) => _run(files, texts));
    _turn = mine.then((_) {}, onError: (_) {});
    return mine;
  }

  Future<List<String>> _run(List<MtFile> files, List<String> texts) async {
    _idle?.cancel();
    if (_pair != files.first.path) _close();
    _pair = files.first.path;
    try {
      final r = await (_engine ??= _Worker()).ask({'cmd': 'translate', 'files': _list(files), 'texts': texts});
      _idle = Timer(const Duration(seconds: 20), _close);
      return [for (final x in r! as List) '$x'];
    } catch (_) {
      _close();
      rethrow;
    }
  }

  void _close() {
    _engine?.end();
    _engine = null;
    _pair = null;
  }
}

class _Worker {
  _Worker() {
    // Beside the page, wherever the app is served from (/aljoud/app/).
    _w = web.Worker(Uri.parse(web.document.baseURI).resolve('mt/mt-worker.js').toString().toJS);
    _w.onmessage = ((web.MessageEvent e) => _heard(e.data as JSObject)).toJS;
    // Before its first word: its own file did not come.
    _w.onerror = ((JSAny? _) {
      end(_spoke ? 'engine' : 'network');
    }).toJS;
  }
  late final web.Worker _w;
  final _asked = <int, (Completer<Object?>, void Function(int)?)>{};
  int _n = 0;
  bool _spoke = false, dead = false;

  Future<Object?> ask(Map<String, Object?> m, [void Function(int got)? got]) {
    final done = Completer<Object?>();
    _asked[++_n] = (done, got);
    _w.postMessage({'id': _n, ...m}.jsify());
    return done.future;
  }

  void _heard(JSObject m) {
    _spoke = true;
    final id = (m['id']! as JSNumber).toDartInt;
    if (m['got'] case final JSAny got) return _asked[id]?.$2?.call((got as JSNumber).toDartInt);
    final done = _asked.remove(id)?.$1;
    if (m['error'] case final JSAny error) {
      done?.completeError(EngineFailure((error as JSString).toDart));
    } else {
      done?.complete(m['ok'].dartify());
    }
  }

  void _failAll(String code) {
    final all = [..._asked.values];
    _asked.clear();
    for (final x in all) {
      x.$1.completeError(EngineFailure(code));
    }
  }

  void end([String code = 'cancelled']) {
    dead = true;
    _w.terminate();
    _failAll(code);
  }
}
