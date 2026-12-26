/// One-tap in-app updater: downloads the release named by `latest.json` in
/// the background and hands it to the platform installer.
///
/// * Windows: the Inno Setup installer runs silently ([windowsInstallerArgs]);
///   `installer.iss` relaunches the app after a silent install with
///   `/RELAUNCH=1`, and the app exits right after starting it. App data lives
///   in `%APPDATA%` (path_provider's support directory), never in the install
///   folder, so installing over the old version keeps it.
/// * Android: the system package installer opens the APK (open_filex's
///   FileProvider). Without the «install unknown apps» permission the user is
///   sent to its settings page first ([UpdatePlatformOps.canInstallPackages]).
/// * iOS (SideStore) and anything else: the download page opens, no download.
library;

import 'dart:async';
import 'dart:io';

import 'package:cryptography/cryptography.dart' show Sha256;
import 'package:flutter/services.dart';
import 'package:gold_core/gold_core.dart' show tx, tr;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'update_service.dart';

/// Where the app runs, as far as updating goes.
enum UpdatePlatform { android, windows, ios, web, other }

UpdatePlatform updatePlatformOf(TargetPlatform p) => switch (p) {
  TargetPlatform.android => UpdatePlatform.android,
  TargetPlatform.windows => UpdatePlatform.windows,
  TargetPlatform.iOS => UpdatePlatform.ios,
  _ => UpdatePlatform.other,
};

/// What tapping «حدّث» does.
enum UpdateRoute {
  /// Download in the background, then install from inside the app.
  downloadAndInstall,

  /// Open the download page (iOS / SideStore, other platforms, no direct file).
  openPage,
}

/// Android installs an `.apk`, Windows an Inno Setup `…-setup.exe` (the
/// portable zip cannot be installed silently); everything else opens the page.
UpdateRoute updateRouteFor(UpdatePlatform platform, UpdateInfo info) {
  final path = Uri.tryParse(info.downloadUrl ?? '')?.path.toLowerCase() ?? '';
  return switch (platform) {
    UpdatePlatform.android when path.endsWith('.apk') => UpdateRoute.downloadAndInstall,
    UpdatePlatform.windows when path.endsWith('.exe') => UpdateRoute.downloadAndInstall,
    _ => UpdateRoute.openPage,
  };
}

/// File name of the download (last segment of the URL, e.g.
/// `dar_dahab-1.2.9-setup.exe`), kept to safe characters.
String updateFileName(UpdateInfo info) {
  final seg = Uri.tryParse(info.downloadUrl ?? '')?.pathSegments.where((s) => s.isNotEmpty).lastOrNull ?? '';
  final clean = seg.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  return clean.isEmpty ? 'update-${info.build}' : clean;
}

/// Arguments of the silent Windows install. `/RELAUNCH=1` makes the
/// installer's [Run] entry start the app again once the files are in place.
const windowsInstallerArgs = ['/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CLOSEAPPLICATIONS', '/RELAUNCH=1'];

/// The red/gold dot (settings tab, header): a newer build is known
/// (`build`) and the forced «تحديث مطلوب» gate is not covering the app (an
/// OPTIONAL release, or developer «مهلة» running). Never blocks anything.
bool updateBadgeVisible(UpdateInfo? available, {required bool forcedBlocking}) => available != null && !forcedBlocking;

/// The forced gate covers the app only when this build is below the
/// manifest's `min_build` ([UpdateInfo.mandatory], a REQUIRED release),
/// unless the developer «مهلة» is running (unchanged grace rules).
bool forcedUpdateBlocks(UpdateInfo? available, {required bool graceActive}) => available != null && available.mandatory && !graceActive;

// ---------------------------------------------------------------------------
// Flow states

sealed class UpdateFlow {
  const UpdateFlow();
}

/// Nothing started.
class UpdateIdle extends UpdateFlow {
  const UpdateIdle();
}

/// Downloading [info]; [total] is null when neither the manifest nor the
/// server gave a size.
class UpdateDownloading extends UpdateFlow {
  const UpdateDownloading(this.info, {this.received = 0, this.total});
  final UpdateInfo info;
  final int received;
  final int? total;

  /// 0..1, or null when the size is unknown.
  double? get fraction => (total ?? 0) > 0 ? (received / total!).clamp(0, 1).toDouble() : null;
}

/// Download finished and verified; waiting for «إعادة التشغيل» / «تثبيت».
class UpdateReady extends UpdateFlow {
  const UpdateReady(this.info, this.file);
  final UpdateInfo info;
  final File file;
}

/// Android: the «install unknown apps» permission is off for this app.
class UpdateNeedsPermission extends UpdateFlow {
  const UpdateNeedsPermission(this.info, this.file);
  final UpdateInfo info;
  final File file;
}

/// The installer was started (Windows: the app is about to close).
class UpdateInstalling extends UpdateFlow {
  const UpdateInstalling(this.info);
  final UpdateInfo info;
}

class UpdateFailed extends UpdateFlow {
  const UpdateFailed(this.info, this.messageAr);
  final UpdateInfo info;
  final String messageAr;
}

extension UpdateFlowInfo on UpdateFlow {
  /// The release this flow is about (null when idle).
  UpdateInfo? get info => switch (this) {
    UpdateIdle() => null,
    UpdateDownloading(:final info) || UpdateReady(:final info) || UpdateNeedsPermission(:final info) || UpdateInstalling(:final info) || UpdateFailed(:final info) => info,
  };
}

// ---------------------------------------------------------------------------
// Download

class UpdateDownloadException implements Exception {
  const UpdateDownloadException(this.messageAr);
  final String messageAr;
  @override
  String toString() => 'UpdateDownloadException: $messageAr';
}

typedef DownloadProgress = void Function(int received, int? total);

abstract interface class UpdateDownloader {
  /// Downloads [url] to [dest] and returns it. Resumes a `.part` file left by
  /// an interrupted run; fails when the result is not [expectedSize] bytes.
  Future<File> download(Uri url, File dest, {int? expectedSize, DownloadProgress? onProgress});
}

/// [UpdateDownloader] over `dart:io` [HttpClient] (Range requests resume).
class HttpUpdateDownloader implements UpdateDownloader {
  HttpUpdateDownloader({HttpClient Function()? client, this.idleTimeout = const Duration(seconds: 45)})
    : _client = client ?? (() => HttpClient()..connectionTimeout = const Duration(seconds: 15));
  final HttpClient Function() _client;
  final Duration idleTimeout;

  @override
  Future<File> download(Uri url, File dest, {int? expectedSize, DownloadProgress? onProgress}) async {
    if (expectedSize != null && dest.existsSync() && dest.lengthSync() == expectedSize) {
      onProgress?.call(expectedSize, expectedSize);
      return dest; // finished earlier (e.g. the app was closed before installing)
    }
    dest.parent.createSync(recursive: true);
    final part = File('${dest.path}.part');
    var start = part.existsSync() ? part.lengthSync() : 0;
    if (expectedSize != null && start > expectedSize) {
      part.deleteSync();
      start = 0;
    }
    final client = _client();
    try {
      if (expectedSize == null || start < expectedSize) {
        final req = await client.getUrl(url);
        if (start > 0) req.headers.set(HttpHeaders.rangeHeader, 'bytes=$start-');
        final res = await req.close();
        final append = res.statusCode == HttpStatus.partialContent && start > 0;
        if (res.statusCode == HttpStatus.requestedRangeNotSatisfiable && expectedSize != null && start == expectedSize) {
          await res.drain<void>();
        } else {
          if (res.statusCode != HttpStatus.ok && !append) {
            await res.drain<void>();
            throw UpdateDownloadException(tx('السيرفر ردّ ${res.statusCode}', tr('استجابة الخادم {0}', [res.statusCode])));
          }
          if (!append) start = 0;
          final total = expectedSize ?? (res.contentLength >= 0 ? start + res.contentLength : null);
          final sink = part.openWrite(mode: append ? FileMode.append : FileMode.write);
          var received = start;
          onProgress?.call(received, total);
          try {
            await for (final chunk in res.timeout(idleTimeout)) {
              sink.add(chunk);
              received += chunk.length;
              onProgress?.call(received, total);
            }
          } finally {
            await sink.flush();
            await sink.close();
          }
        }
      }
      final got = part.lengthSync();
      if (expectedSize != null && got != expectedSize) {
        if (got > expectedSize) part.deleteSync();
        throw UpdateDownloadException(tx('الملف ما نزل كامل', 'لم يكتمل تنزيل الملف'));
      }
      if (dest.existsSync()) dest.deleteSync();
      return part.renameSync(dest.path);
    } finally {
      client.close(force: true);
    }
  }
}

/// Deletes [file] and throws unless its SHA-256 is [expected] (hex).
Future<void> verifyDownload(File file, String expected) async {
  final sink = Sha256().newHashSink();
  await for (final chunk in file.openRead()) {
    sink.add(chunk);
  }
  sink.close();
  final got = [for (final b in (await sink.hash()).bytes) b.toRadixString(16).padLeft(2, '0')].join();
  if (got == expected.toLowerCase()) return;
  file.deleteSync();
  throw UpdateDownloadException(tr('الملف غير مطابق للإصدار المنشور'));
}

// ---------------------------------------------------------------------------
// Platform side effects (faked in tests)

abstract interface class UpdatePlatformOps {
  /// Folder of downloaded updates (temp / cache; older files are removed).
  Future<Directory> downloadDir();

  /// Windows: starts the installer detached with [windowsInstallerArgs].
  Future<void> runWindowsInstaller(File installer);

  /// Closes the app (the installer replaces the files, then relaunches it).
  Future<void> exitApp();

  /// Android 8+: «install unknown apps» allowed for this app.
  Future<bool> canInstallPackages();

  /// Android: opens that permission's settings page for this app.
  Future<void> openInstallPermissionSettings();

  /// Android: hands the APK to the system package installer.
  Future<bool> openApk(File apk);

  Future<bool> openUrl(String url);
}

class RealUpdatePlatformOps implements UpdatePlatformOps {
  const RealUpdatePlatformOps();

  static const _channel = MethodChannel('app.goldshop/updater');

  @override
  Future<Directory> downloadDir() async => Directory('${(await getTemporaryDirectory()).path}${Platform.pathSeparator}updates');

  @override
  Future<void> runWindowsInstaller(File installer) async {
    final log = '${installer.parent.path}${Platform.pathSeparator}install.log';
    await Process.start(installer.path, [...windowsInstallerArgs, '/LOG=$log'], mode: ProcessStartMode.detached);
  }

  @override
  Future<void> exitApp() async {
    await Future<void>.delayed(const Duration(milliseconds: 400));
    exit(0);
  }

  @override
  Future<bool> canInstallPackages() async {
    try {
      return await _channel.invokeMethod<bool>('canInstallPackages') ?? true;
    } on MissingPluginException {
      return true; // the system installer asks by itself
    } on PlatformException {
      return true;
    }
  }

  @override
  Future<void> openInstallPermissionSettings() async {
    try {
      await _channel.invokeMethod<bool>('openInstallSettings');
    } on Object {
      // nothing to open (older Android): the installer prompts itself
    }
  }

  @override
  Future<bool> openApk(File apk) async {
    final r = await OpenFilex.open(apk.path, type: 'application/vnd.android.package-archive');
    return r.type == ResultType.done;
  }

  @override
  Future<bool> openUrl(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
}

/// User-facing reason of a failed download / install.
String updateErrorAr(Object e) => switch (e) {
  UpdateDownloadException(:final messageAr) => tr('تعذّر تنزيل التحديث: {0}', [messageAr]),
  SocketException() || HttpException() || TimeoutException() => tx('تعذّر تنزيل التحديث — تأكد من الاتصال ثم حاول مرة أخرى', 'تعذّر تنزيل التحديث — تأكد من الاتصال بالإنترنت ثم حاول مرة أخرى'),
  FileSystemException() => tr('تعذّر حفظ ملف التحديث على الجهاز'),
  ProcessException() => tr('تعذّر تشغيل المثبّت'),
  _ => tx('حدث خطأ أثناء التحديث، حاول مرة أخرى', 'حدث خطأ أثناء التحديث، حاول مرة أخرى'),
};
