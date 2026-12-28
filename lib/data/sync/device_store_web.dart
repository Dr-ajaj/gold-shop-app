import 'package:web/web.dart' as web;

import 'sync_queue.dart';

Future<KeyValueStore> openDeviceStore(String shopId) async => WebStore(shopId);

/// The browser keeps no shop data, only what tells the server it is the same
/// browser: without it every page load was a new device («حماية الأجهزة»)
/// and one more line in the sign-in log. And this phone's own choices (the
/// language, the «ثلج» switch): without them the snow came back and the app
/// was Arabic again at every opening (2026-12-26).
class WebStore extends MemoryStore {
  WebStore(this.shopId);
  final String shopId;

  static const kept = {'device_id', 'auth_logged', 'app_language', 'app_theme', 'seasonal_theme', 'features'};
  String _name(String key) => 'shop.$shopId.$key';

  @override
  Future<String?> read(String key) async {
    if (!kept.contains(key)) return super.read(key);
    try {
      return web.window.localStorage.getItem(_name(key)) ?? await super.read(key);
    } catch (_) {
      return super.read(key); // storage closed by the browser's settings
    }
  }

  @override
  Future<void> write(String key, String value) async {
    await super.write(key, value);
    if (!kept.contains(key)) return;
    try {
      web.window.localStorage.setItem(_name(key), value);
    } catch (_) {}
  }
}
