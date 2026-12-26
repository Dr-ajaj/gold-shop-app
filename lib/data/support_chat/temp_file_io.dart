import 'dart:io';

Future<void> deleteTemp(String path) async {
  try {
    await File(path).delete();
  } catch (_) {}
}
