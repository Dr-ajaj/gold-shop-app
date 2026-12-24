import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'backup_vault_base.dart';

/// The installed app: `<support dir>/<shop>/backups/`.
Future<BackupVault> openDeviceVault(String shopId) async => FileVault(Directory('${(await getApplicationSupportDirectory()).path}/$shopId/backups'));

class FileVault implements BackupVault {
  FileVault(this.dir);
  final Directory dir;
  File _f(String n) => File('${dir.path}/$n');

  @override
  Future<List<String>> names() async => await dir.exists()
      ? [
          await for (final e in dir.list())
            if (e is File && !e.path.endsWith('.tmp')) e.uri.pathSegments.last,
        ]
      : [];
  @override
  Future<String?> read(String name) async => await _f(name).exists() ? _f(name).readAsString() : null;
  @override
  Future<void> write(String name, String value) async {
    await dir.create(recursive: true);
    final tmp = File('${_f(name).path}.tmp');
    await tmp.writeAsString(value, flush: true);
    await tmp.rename(_f(name).path);
  }

  @override
  Future<void> delete(String name) async {
    if (await _f(name).exists()) await _f(name).delete();
  }
}
