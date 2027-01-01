import 'on_device.dart';

/// Android and Windows have no engine yet: no translate button there.
MtEngine? deviceEngine(String url, Future<Map<String, String>> Function() headers) => null;
