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

import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_core/gold_core.dart' show tr, tx;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// A line of [DeliveryResult] / the export, in the app's language: the files
/// are made in Arabic, so the line comes in Arabic too.
String deliveryText(String ar) {
  const saved = 'تم الحفظ في: ';
  if (ar.startsWith(saved)) return tr('تم الحفظ في: {0}', [ar.substring(saved.length)]);
  final m = RegExp(r'^(.*?) \((.*)\)$', dotAll: true).firstMatch(ar);
  return m == null ? tr(ar) : '${tr(m[1]!)} (${m[2]})';
}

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

/// `Platform` throws on the web, so the web is asked about first.
bool get _isDesktop => !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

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
    // Web (PWA): no file system; the browser shares the bytes (Safari share
    // sheet) or, where sharing files is not supported, downloads them.
    if (kIsWeb) {
      final r = await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(bytes, mimeType: mime, name: filename)],
          fileNameOverrides: [filename],
          subject: filename,
          text: text,
          sharePositionOrigin: sharePositionOrigin ?? const Rect.fromLTWH(0, 0, 1, 1),
        ),
      );
      if (r.status == ShareResultStatus.dismissed) return const DeliveryResult(message: 'تم الإلغاء', cancelled: true);
      return const DeliveryResult(message: 'الملف جاهز ✓');
    }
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

/// Windows only: when the customer has a phone number, put the image on the
/// clipboard and open WhatsApp straight on that number's chat (no need to
/// save the contact) — the user presses Ctrl+V then Send. Anything else
/// (no number, not Windows, or a step fails) goes to [base] unchanged.
class WhatsAppDirectDelivery implements FileDelivery {
  const WhatsAppDirectDelivery({required this.base, required this.phoneDigits});

  final FileDelivery base;

  /// International digits for wa.me (e.g. 9639xxxxxxxx); empty = no number.
  final String phoneDigits;

  @override
  Future<DeliveryResult> deliver({
    required Uint8List bytes,
    required String filename,
    required String mime,
    String? text,
    Rect? sharePositionOrigin,
  }) async {
    // Not on the web: `Platform` throws there («تعذّر التصدير» on every invoice).
    if (!kIsWeb && Platform.isWindows && phoneDigits.length >= 9 && mime.startsWith('image/')) {
      try {
        final tmp = await getTemporaryDirectory();
        final f = File(p.join(tmp.path, filename));
        await f.writeAsBytes(bytes, flush: true);
        final path = f.path.replaceAll("'", "''");
        final clip = await Process.run('powershell', [
          '-NoProfile',
          '-STA',
          '-Command',
          "Add-Type -AssemblyName System.Windows.Forms; Add-Type -AssemblyName System.Drawing; "
              "\$img = [System.Drawing.Image]::FromFile('$path'); "
              "[System.Windows.Forms.Clipboard]::SetImage(\$img); \$img.Dispose()",
        ]);
        if (clip.exitCode == 0) {
          final open = await Process.run('cmd', ['/c', 'start', '', 'whatsapp://send?phone=$phoneDigits']);
          if (open.exitCode != 0) {
            await Process.run('cmd', ['/c', 'start', '', 'https://wa.me/$phoneDigits']);
          }
          return DeliveryResult(message: tx('فُتح واتساب على الزبون — اضغط Ctrl+V ثم إرسال', 'تم فتح محادثة العميل في واتساب — اضغط Ctrl+V ثم إرسال'), path: f.path);
        }
      } on Object {
        // fall back below
      }
    }
    return base.deliver(bytes: bytes, filename: filename, mime: mime, text: text, sharePositionOrigin: sharePositionOrigin);
  }
}
