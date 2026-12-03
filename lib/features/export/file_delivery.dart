/// Hands a generated file (PDF / Excel / PNG) to the user, per platform:
///
/// * Android / iOS — the system share sheet (share_plus): WhatsApp, Drive,
///   "Save to Files"…
/// * Windows / macOS / Linux — saved into the Downloads folder (a unique name
///   is picked, nothing is overwritten); the path is returned to be shown.
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// What happened to a delivered file.
class DeliveryResult {
  const DeliveryResult({required this.message, this.path, this.cancelled = false});

  /// Arabic line for the UI («تم الحفظ في …»).
  final String message;

  /// Where the file lives (saved copy or the temp file that was shared).
  final String? path;

  /// The user dismissed the share sheet.
  final bool cancelled;
}

abstract interface class FileDelivery {
  /// [text] is an optional caption for share targets that accept one.
  Future<DeliveryResult> deliver({
    required Uint8List bytes,
    required String filename,
    required String mime,
    String? text,
    Rect? sharePositionOrigin,
  });
}

bool get _isDesktop => Platform.isWindows || Platform.isMacOS || Platform.isLinux;

class PlatformFileDelivery implements FileDelivery {
  const PlatformFileDelivery();

  @override
  Future<DeliveryResult> deliver({
    required Uint8List bytes,
    required String filename,
    required String mime,
    String? text,
    Rect? sharePositionOrigin,
  }) async {
    // Windows: try the native Windows share sheet first (WhatsApp Desktop
    // shows up there); if it is unavailable or fails, fall back to Downloads.
    if (Platform.isWindows) {
      try {
        final tmp = await getTemporaryDirectory();
        final f = File(p.join(tmp.path, filename));
        await f.writeAsBytes(bytes, flush: true);
        final r = await SharePlus.instance.share(
          ShareParams(
            files: [XFile(f.path, mimeType: mime, name: filename)],
            subject: filename,
            text: text,
            sharePositionOrigin: sharePositionOrigin ?? const Rect.fromLTWH(0, 0, 1, 1),
          ),
        );
        if (r.status == ShareResultStatus.dismissed) {
          return DeliveryResult(message: 'تم الإلغاء', path: f.path, cancelled: true);
        }
        if (r.status != ShareResultStatus.unavailable) {
          return DeliveryResult(message: 'الملف جاهز ✓', path: f.path);
        }
      } on Object {
        // fall through to saving in Downloads
      }
    }
    if (_isDesktop) {
      final dir = await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
      final file = _unique(dir.path, filename);
      await file.create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);
      return DeliveryResult(message: 'تم الحفظ في: ${file.path}', path: file.path);
    }
    final tmp = await getTemporaryDirectory();
    final file = File(p.join(tmp.path, filename));
    await file.writeAsBytes(bytes, flush: true);
    final r = await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: mime, name: filename)],
        subject: filename,
        text: text,
        // iOS/iPadOS needs a non-empty origin rect or the sheet never shows.
        sharePositionOrigin: sharePositionOrigin ?? const Rect.fromLTWH(0, 0, 1, 1),
      ),
    );
    if (r.status == ShareResultStatus.dismissed) {
      return DeliveryResult(message: 'تم الإلغاء', path: file.path, cancelled: true);
    }
    return DeliveryResult(message: 'الملف جاهز ✓', path: file.path);
  }

  static File _unique(String dir, String filename) {
    final base = p.basenameWithoutExtension(filename), ext = p.extension(filename);
    var f = File(p.join(dir, filename));
    for (var i = 2; f.existsSync(); i++) {
      f = File(p.join(dir, '$base ($i)$ext'));
    }
    return f;
  }
}

/// Tests override this with a recording fake.
final fileDeliveryProvider = Provider<FileDelivery>((ref) => const PlatformFileDelivery());
