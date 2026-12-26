/// Where the offline copy lives: encrypted files in the installed app, memory
/// in the browser (online only: between visits it keeps only the device's id).
library;

export 'device_store_io.dart' if (dart.library.js_interop) 'device_store_web.dart';
