abstract interface class BackupVault {
  Future<List<String>> names();
  Future<String?> read(String name);
  Future<void> write(String name, String value);
  Future<void> delete(String name);
}

class MemoryVault implements BackupVault {
  final Map<String, String> data = {};
  @override
  Future<List<String>> names() async => data.keys.toList();
  @override
  Future<String?> read(String name) async => data[name];
  @override
  Future<void> write(String name, String value) async => data[name] = value;
  @override
  Future<void> delete(String name) async => data.remove(name);
}
