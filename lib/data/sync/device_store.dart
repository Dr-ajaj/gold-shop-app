/// Where the offline copy lives: encrypted files in the installed app, memory
/// in the browser (online only, nothing is kept between visits).
library;

export 'device_store_io.dart' if (dart.library.js_interop) 'device_store_web.dart';
