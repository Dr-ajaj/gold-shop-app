/// Where the encrypted copies stay on this device: files in the installed app,
/// IndexedDB in the browser.
library;

export 'backup_vault_base.dart';
export 'backup_vault_io.dart' if (dart.library.js_interop) 'backup_vault_web.dart';
