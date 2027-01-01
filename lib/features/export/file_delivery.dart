/// Hands a generated file (PDF / Excel / PNG) to the user, per platform:
///
/// * Android / iOS — the system share sheet (share_plus): WhatsApp, Drive,
///   "Save to Files"…
/// * Windows / macOS / Linux — saved into the Downloads folder (a unique name
///   is picked, nothing is overwritten); the path is returned to be shown.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_core/gold_core.dart' show tx;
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
  const WhatsAppDirectDelivery({required this.base, required this.phoneDigits, this.prefillChat = false});

  final FileDelivery base;

  /// International digits for wa.me (e.g. 9639xxxxxxxx); empty = no number.
  final String phoneDigits;

  /// Also type [deliver]'s `text` into the chat's message box (invoices).
  final bool prefillChat;

  /// The chat link with [text] as the typed message. `'` is encoded too, so
  /// the link can sit inside a PowerShell single-quoted string.
  static String chatLink(String scheme, String phoneDigits, String text) {
    final q = Uri.encodeComponent(text).replaceAll("'", '%27');
    return scheme == 'whatsapp' ? 'whatsapp://send?phone=$phoneDigits&text=$q' : 'https://wa.me/$phoneDigits?text=$q';
  }

  /// `cmd start` would cut the link at `&`, so a link with words goes through
  /// PowerShell.
  Future<void> _openChat(String? text) async {
    if (prefillChat && text != null) {
      Future<ProcessResult> start(String scheme) => Process.run('powershell', [
        '-NoProfile',
        '-Command',
        "\$ErrorActionPreference = 'Stop'; Start-Process '${chatLink(scheme, phoneDigits, text)}'",
      ]);
      if ((await start('whatsapp')).exitCode != 0) await start('https');
      return;
    }
    final open = await Process.run('cmd', ['/c', 'start', '', 'whatsapp://send?phone=$phoneDigits']);
    if (open.exitCode != 0) {
      await Process.run('cmd', ['/c', 'start', '', 'https://wa.me/$phoneDigits']);
    }
  }

  /// PowerShell that does the paste for the user: image on the clipboard, open
  /// the chat, and only once WhatsApp is the window in front press Ctrl+V for
  /// the image, then again for [text] in its caption. It never presses Enter.
  /// Exit 0 = both are in place, 3 = image pasted but [text] is still on the
  /// clipboard, anything else = nothing was pasted.
  static String autoPasteScript(String imagePath, String phoneDigits, String text) {
    final path = imagePath.replaceAll("'", "''");
    final words = base64Encode(utf8.encode(text));
    return r'''
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -Namespace GoldShop -Name Win -MemberDefinition @'
[DllImport("user32.dll")] public static extern System.IntPtr GetForegroundWindow();
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(System.IntPtr h, out uint id);
[DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, System.UIntPtr extra);
'@
function Test-WhatsAppInFront {
  $id = [uint32]0
  [void][GoldShop.Win]::GetWindowThreadProcessId([GoldShop.Win]::GetForegroundWindow(), [ref]$id)
  $p = Get-Process -Id $id -ErrorAction SilentlyContinue
  return [bool]($p -and ($p.ProcessName -like 'WhatsApp*' -or $p.MainWindowTitle -eq 'WhatsApp'))
}
# Virtual keys (Ctrl, V): the same under an Arabic keyboard layout.
function Send-Paste {
  [GoldShop.Win]::keybd_event(0x11, 0, 0, [System.UIntPtr]::Zero)
  [GoldShop.Win]::keybd_event(0x56, 0, 0, [System.UIntPtr]::Zero)
  [GoldShop.Win]::keybd_event(0x56, 0, 2, [System.UIntPtr]::Zero)
  [GoldShop.Win]::keybd_event(0x11, 0, 2, [System.UIntPtr]::Zero)
}
$running = [bool](Get-Process -Name 'WhatsApp*' -ErrorAction SilentlyContinue)
$image = [System.Drawing.Image]::FromFile('$path')
[System.Windows.Forms.Clipboard]::SetImage($image)
Start-Process 'whatsapp://send?phone=$phoneDigits'
$until = (Get-Date).AddSeconds(15)
while (-not (Test-WhatsAppInFront)) {
  if ((Get-Date) -gt $until) { exit 2 }
  Start-Sleep -Milliseconds 300
}
if ($running) { Start-Sleep -Milliseconds 2000 } else { Start-Sleep -Milliseconds 7000 }
if (-not (Test-WhatsAppInFront)) { exit 2 }
Send-Paste
Start-Sleep -Milliseconds 1500
$message = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String('$words'))
[System.Windows.Forms.Clipboard]::SetText($message)
if (-not (Test-WhatsAppInFront)) { exit 3 }
Send-Paste
Start-Sleep -Milliseconds 700
[System.Windows.Forms.Clipboard]::SetImage($image)
$image.Dispose()
exit 0
'''
        .replaceAll(r'$path', path)
        .replaceAll(r'$phoneDigits', phoneDigits)
        .replaceAll(r'$words', words);
  }

  /// Runs [autoPasteScript]; returns its exit code, or 1 if it could not run.
  Future<int> _autoPaste(String imagePath, String text) async {
    try {
      final script = File('$imagePath.ps1');
      await script.writeAsString('\uFEFF${autoPasteScript(imagePath, phoneDigits, text)}', flush: true);
      final r = await Process.run('powershell', [
        '-NoProfile',
        '-STA',
        '-WindowStyle',
        'Hidden',
        '-ExecutionPolicy',
        'Bypass',
        '-File',
        script.path,
      ]);
      return r.exitCode;
    } on Object {
      return 1;
    }
  }

  @override
  Future<DeliveryResult> deliver({
    required Uint8List bytes,
    required String filename,
    required String mime,
    String? text,
    Rect? sharePositionOrigin,
  }) async {
    if (Platform.isWindows && phoneDigits.length >= 9 && mime.startsWith('image/')) {
      try {
        final tmp = await getTemporaryDirectory();
        final f = File(p.join(tmp.path, filename));
        await f.writeAsBytes(bytes, flush: true);
        if (prefillChat && text != null) {
          final code = await _autoPaste(f.path, text);
          if (code == 0) {
            return DeliveryResult(message: tx('الفاتورة والرسالة جاهزين بواتساب — اضغط إرسال', 'الفاتورة والرسالة جاهزتان في واتساب — اضغط إرسال'), path: f.path);
          }
          if (code == 3) {
            return DeliveryResult(message: tx('انلصقت الفاتورة — اضغط Ctrl+V للرسالة ثم إرسال', 'تم لصق الفاتورة — اضغط Ctrl+V للرسالة ثم إرسال'), path: f.path);
          }
          // nothing pasted: the manual way below
        }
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
          await _openChat(text);
          return DeliveryResult(message: tx('فُتح واتساب على الزبون — اضغط Ctrl+V ثم إرسال', 'تم فتح محادثة العميل في واتساب — اضغط Ctrl+V ثم إرسال'), path: f.path);
        }
      } on Object {
        // fall back below
      }
    }
    return base.deliver(bytes: bytes, filename: filename, mime: mime, text: text, sharePositionOrigin: sharePositionOrigin);
  }
}
