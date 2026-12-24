import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/pieces/photo_shrink.dart';
import 'package:gold_shop_app/data/pieces/photo_size.dart';
import 'package:gold_shop_app/data/pieces/piece_photos.dart';
import 'package:gold_shop_app/features/pieces/piece_form.dart';
import 'package:webp_lossy/webp_lossy.dart';

Future<(Uint8List, int, int)> _rgba(Uint8List bytes) async {
  final image = (await (await ui.instantiateImageCodec(bytes)).getNextFrame()).image;
  return ((await image.toByteData())!.buffer.asUint8List(), image.width, image.height);
}

/// Mean difference of the picture in dB (over 35 looks the same).
double _psnr(Uint8List a, Uint8List b) {
  var sum = 0.0;
  for (var i = 0; i < a.length; i++) {
    sum += (a[i] - b[i]) * (a[i] - b[i]);
  }
  return 10 * log(255 * 255 / (sum / (a.length * 3 / 4))) / ln10;
}

Future<Uint8List> _png(int w, int h, void Function(ui.Canvas) draw) async {
  final r = ui.PictureRecorder();
  draw(ui.Canvas(r));
  final image = await r.endRecording().toImage(w, h);
  return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

/// A «tag» in the file's EXIF that says: show turned a quarter (6).
Uint8List _turned(Uint8List jpeg) => Uint8List.fromList([
  0xFF, 0xD8, 0xFF, 0xE1, 0, 34, ...'Exif'.codeUnits, 0, 0, ...'MM'.codeUnits, 0, 42, 0, 0, 0, 8, //
  0, 1, 0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, 6, 0, 0, 0, 0, 0, 0,
  ...jpeg.skip(2),
]);

void main() {
  final samples = Directory('assets/sample_pieces').listSync().whereType<File>().where((f) => f.path.endsWith('.jpg')).toList();

  test('the longest side becomes 1000, small photos are never enlarged', () {
    expect(photoSize(4000, 3000), (1000, 750));
    expect(photoSize(3000, 4000), (750, 1000));
    expect(photoSize(500, 400), (500, 400));
    expect(photoSize(9000, 2), (1000, 1));
  });

  test('averaging keeps flat colour and the mean of thin lines', () {
    const w = 35, h = 21;
    final flat = Uint8List(w * h * 4)..fillRange(0, w * h * 4, 200);
    expect(averageDown(flat, w, h, 10, 6).toSet(), {200});
    // Every 5th column white: 20% grey at a fifth of the size.
    final lines = Uint8List(100 * 10 * 4);
    for (var i = 0; i < 1000; i++) {
      if (i % 5 == 0) lines.fillRange(i * 4, i * 4 + 4, 255);
    }
    expect(averageDown(lines, 100, 10, 20, 2).toSet(), {51});
  });

  test('jewellery photos: smaller WebP that looks the same', () async {
    expect(samples, isNotEmpty);
    for (final f in samples) {
      final (px, w, h) = await _rgba(f.readAsBytesSync());
      final webp = encodeWebpLossy(px, w, h);
      expect(PiecePhotos.extensionOf(webp), 'webp');
      final (back, bw, bh) = await _rgba(webp);
      expect((bw, bh), (w, h));
      expect(_psnr(px, back), greaterThan(33), reason: f.path);
      expect(webp.length, lessThan(f.lengthSync()), reason: f.path);
    }
  });

  test('odd sizes and a single pixel', () async {
    for (final (w, h) in [(1, 1), (17, 1), (33, 47)]) {
      final px = Uint8List(w * h * 4)..fillRange(0, w * h * 4, 255);
      final (_, bw, bh) = await _rgba(encodeWebpLossy(px, w, h));
      expect((bw, bh), (w, h));
    }
  });

  test('a big original is brought under the limit, upright', () async {
    final big = await _png(2400, 1600, (c) {
      final rnd = Random(1);
      c.drawColor(const ui.Color(0xFFEEE8DD), ui.BlendMode.src);
      for (var i = 0; i < 20000; i++) {
        c.drawCircle(ui.Offset(rnd.nextDouble() * 2400, rnd.nextDouble() * 1600), 6, ui.Paint()..color = ui.Color(0xFF000000 | rnd.nextInt(0xFFFFFF)));
      }
    });
    expect(big.length, greaterThan(PiecePhotos.maxBytes));
    final small = (await shrinkPhoto(big))!;
    expect(PiecePhotos.extensionOf(small), 'webp');
    expect(small.length, lessThan(PiecePhotos.maxBytes));
    final (_, w, h) = await _rgba(small);
    expect((w, h), (1000, 667));

    final (_, tw, th) = await _rgba((await shrinkPhoto(_turned(samples.first.readAsBytesSync())))!);
    expect((tw, th), (400, 500));
  });

  test('a cut-out keeps its transparency', () async {
    final cut = await _png(1500, 1500, (c) => c.drawCircle(const ui.Offset(750, 750), 500, ui.Paint()..color = const ui.Color(0xFFD4AF37)));
    final small = (await shrinkPhoto(cut))!;
    expect(PiecePhotos.extensionOf(small), 'png');
    final (px, w, _) = await _rgba(small);
    expect(w, 1000);
    expect(px[3], 0);
    expect(px[(500 * 1000 + 500) * 4 + 3], 255);
    // Already small: left alone.
    expect(await shrinkPhoto(small), isNull);
  });

  test('unreadable file is left as it is', () async {
    expect(await shrinkPhoto(Uint8List.fromList([1, 2, 3])), isNull);
  });

  test('the switch: open unless the server closes it', () async {
    final f = FeatureStore.memory();
    expect(f.isOpen(Features.photoWebp), isTrue);
    await f.apply({'open': [], 'known': ['photo_webp']}, now: DateTime(2026));
    expect(f.isOpen(Features.photoWebp), isFalse);
  });

  test('the picker: WebP with the switch open, JPEG as before when closed', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('plugins.flutter.io/image_picker');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    Object? asked;
    messenger.setMockMethodCallHandler(channel, (c) async {
      asked = (c.arguments as Map)['imageQuality'];
      return samples.first.path;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    Future<Uint8List?> pick({required bool open}) async {
      final c = ProviderContainer(overrides: [featureOpenProvider(Features.photoWebp).overrideWithValue(open)]);
      addTearDown(c.dispose);
      return c.read(piecePhotoPickerProvider)(camera: false);
    }

    expect(PiecePhotos.extensionOf((await pick(open: true))!), 'webp');
    expect(asked, 100);
    expect(await pick(open: false), samples.first.readAsBytesSync());
    expect(asked, 85);
  });
}
