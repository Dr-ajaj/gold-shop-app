import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'sealed_store.dart';
import 'sync_queue.dart';

Future<KeyValueStore> openDeviceStore(String shopId) async {
  final dir = Directory('${(await getApplicationSupportDirectory()).path}/$shopId');
  final guard = Platform.isAndroid ? const AndroidKeyGuard() : Platform.isWindows ? const WindowsKeyGuard() : null;
  // iPhone and Mac: the system already encrypts the app's files with the
  // device passcode.
  if (guard == null) return FileStore(dir);
  try {
    return await SealedStore.open(dir, guard);
  } catch (_) {
    return FileStore(dir);
  }
}

/// An AES key that never leaves the Android Keystore (see MainActivity).
class AndroidKeyGuard implements KeyGuard {
  const AndroidKeyGuard();
  static const _channel = MethodChannel('app.goldshop/device');
  Future<List<int>> _call(String m, List<int> b) async => (await _channel.invokeMethod<Uint8List>(m, Uint8List.fromList(b)))!;
  @override
  Future<List<int>> wrap(List<int> key) => _call('wrap', key);
  @override
  Future<List<int>> unwrap(List<int> wrapped) => _call('unwrap', wrapped);
}

final class _Blob extends Struct {
  @Uint32()
  external int size;
  external Pointer<Uint8> data;
}

typedef _ProtectC = Int32 Function(Pointer<_Blob>, Pointer<Void>, Pointer<Void>, Pointer<Void>, Pointer<Void>, Uint32, Pointer<_Blob>);
typedef _Protect = int Function(Pointer<_Blob>, Pointer<Void>, Pointer<Void>, Pointer<Void>, Pointer<Void>, int, Pointer<_Blob>);

/// Windows DPAPI: only the same Windows account can open it.
class WindowsKeyGuard implements KeyGuard {
  const WindowsKeyGuard();

  static List<int> _run(String name, List<int> bytes) {
    final f = DynamicLibrary.open('crypt32.dll').lookupFunction<_ProtectC, _Protect>(name);
    final free = DynamicLibrary.open('kernel32.dll').lookupFunction<Pointer<Void> Function(Pointer<Void>), Pointer<Void> Function(Pointer<Void>)>('LocalFree');
    return using((a) {
      final input = a<_Blob>(), output = a<_Blob>();
      final data = a<Uint8>(bytes.length);
      data.asTypedList(bytes.length).setAll(0, bytes);
      input.ref
        ..size = bytes.length
        ..data = data;
      const noUi = 1;
      if (f(input, nullptr, nullptr, nullptr, nullptr, noUi, output) == 0) throw const OSError('DPAPI');
      try {
        return List.of(output.ref.data.asTypedList(output.ref.size));
      } finally {
        free(output.ref.data.cast());
      }
    });
  }

  @override
  Future<List<int>> wrap(List<int> key) async => _run('CryptProtectData', key);
  @override
  Future<List<int>> unwrap(List<int> wrapped) async => _run('CryptUnprotectData', wrapped);
}
