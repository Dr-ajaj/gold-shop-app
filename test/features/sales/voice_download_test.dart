import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/features/sales/voice/windows_voice_io.dart';

/// The language file arrives from the second source when the first has none,
/// goes on from a half file, and a damaged one never counts.
void main() {
  final bytes = List<int>.generate(200000, (i) => i % 251);
  late HttpServer server;
  late Directory dir;
  late String base;
  final ranges = <String?>[];

  setUp(() async {
    ranges.clear();
    dir = await Directory.systemTemp.createTemp('voice');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    server.listen((r) async {
      if (r.uri.path.startsWith('/none/')) {
        r.response.statusCode = 404;
      } else {
        final range = r.headers.value(HttpHeaders.rangeHeader);
        ranges.add(range);
        final from = range == null ? 0 : int.parse(range.substring(6, range.length - 1));
        r.response.statusCode = range == null ? 200 : 206;
        r.response.add(bytes.sublist(from));
      }
      await r.response.close();
    });
  });
  tearDown(() async {
    await server.close(force: true);
    await dir.delete(recursive: true);
  });

  Future<VoiceFile> file([List<int>? of]) async {
    final sum = (await Sha256().hash(of ?? bytes)).bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return (name: 'm.bin', bytes: bytes.length, sha256: sum);
  }

  test('second source, going on from half a file', () async {
    File('${dir.path}/m.bin.part').writeAsBytesSync(bytes.sublist(0, 80000));
    final steps = await downloadVoiceModelFiles(dir, sources: ['$base/none/', '$base/ok/'], files: [await file()]).toList();
    expect(steps.last, 1);
    expect(ranges, ['bytes=80000-']);
    expect(File('${dir.path}/m.bin').readAsBytesSync(), bytes);
  });

  test('a damaged file is thrown away', () async {
    final wrong = await file([1, 2, 3]);
    await expectLater(downloadVoiceModelFiles(dir, sources: ['$base/ok/'], files: [wrong]).toList(), throwsA(isA<HttpException>()));
    expect(dir.listSync(), isEmpty);
  });
}
