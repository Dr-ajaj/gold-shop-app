import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';

void main() {
  test('voice and picture are sent with no text; closing removes everything', () async {
    final b = FakeBackend(signedInAs: Role.owner);
    final rec = b.supportChat.recorder!;
    await rec.start();
    await b.supportChat.send('', media: await rec.stop());
    await b.supportChat.send('', media: SupportMedia.image(Uint8List(1)));
    final mine = (await b.supportChat.thread()).where((m) => !m.fromDeveloper).toList();
    expect(mine.map((m) => m.media?.kind), [SupportMediaKind.voice, SupportMediaKind.image]);
    b.supportChat.close();
    expect(await b.supportChat.thread(), isEmpty);
  });
}
