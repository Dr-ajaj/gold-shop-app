import 'package:gold_core/gold_core.dart' show tr;
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/data/providers.dart';
import 'package:url_launcher/url_launcher.dart';

import 'data/app_updater.dart';
import 'data/update_service.dart';
import 'settings_providers.dart' show appBuildProvider;
import 'widgets/force_update_gate.dart' show updateTarget;

final updatePlatformProvider = Provider<UpdatePlatform>((ref) => kIsWeb ? UpdatePlatform.web : updatePlatformOf(defaultTargetPlatform));
final updateDownloaderProvider = Provider<UpdateDownloader>((ref) => HttpUpdateDownloader());
final updatePlatformOpsProvider = Provider<UpdatePlatformOps>((ref) => const RealUpdatePlatformOps());

/// Newest build named by any latest.json check of this run (forced gate,
/// settings, «حول التطبيق»); null = up to date / never read.
final knownUpdateProvider = NotifierProvider<KnownUpdate, UpdateInfo?>(KnownUpdate.new);

class KnownUpdate extends Notifier<UpdateInfo?> {
  @override
  UpdateInfo? build() => null;

  /// Applies a check: newer build → it; up to date → none; failed → unchanged.
  void note(UpdateResult r) {
    switch (r) {
      case UpdateAvailable(:final info):
        state = info;
      case UpToDate():
        state = null;
      case UpdateUnknown():
        break;
    }
  }
}

/// Developer «مهلة» running (the forced gate steps aside).
final updateGraceActiveProvider = Provider<bool>((ref) {
  ref.watch(writeLockReasonProvider); // re-read on lock marks (grace set / cleared)
  return ref.watch(writeLockProvider)?.graceActive ?? false;
});

/// The newer build the forced «تحديث مطلوب» gate shows (null = not blocking).
final forcedUpdateProvider = Provider<UpdateInfo?>((ref) {
  final known = ref.watch(knownUpdateProvider);
  final grace = ref.watch(updateGraceActiveProvider);
  if (forcedUpdateBlocks(known, graceActive: grace)) return known;
  // The shop's own server wants a newer build (`app_config.min_build`, set
  // per shop from the hub, or a GS426 answer): block too once latest.json
  // names a build that reaches it, so the gate's button has something to
  // install. Without one the write lock alone stops data entry.
  ref.watch(writeLockReasonProvider);
  final required = ref.watch(writeLockProvider)?.requiredBuildSeen ?? 0;
  return serverForcedUpdate(known, requiredBuild: required, currentBuild: ref.watch(appBuildProvider), graceActive: grace);
});

/// Pure part of [forcedUpdateProvider] for the server's `min_build`.
UpdateInfo? serverForcedUpdate(UpdateInfo? known, {required int requiredBuild, required int currentBuild, required bool graceActive}) {
  if (known == null || graceActive || currentBuild <= 0) return null;
  if (requiredBuild <= currentBuild || known.build < requiredBuild) return null;
  return known;
}

/// Small «تحديث جديد» dot on the settings tab and in the header.
final updateBadgeProvider = Provider<bool>((ref) {
  return updateBadgeVisible(ref.watch(knownUpdateProvider), forcedBlocking: ref.watch(forcedUpdateProvider) != null);
});

final appUpdaterProvider = NotifierProvider<AppUpdater, UpdateFlow>(AppUpdater.new);

/// Runs one update: download (in the background, the user keeps working),
/// then install on tap (or right away with `autoInstall`, used by the forced
/// gate whose button means «download and install»).
class AppUpdater extends Notifier<UpdateFlow> {
  @override
  UpdateFlow build() => const UpdateIdle();

  UpdatePlatform get platform => ref.read(updatePlatformProvider);
  UpdatePlatformOps get _ops => ref.read(updatePlatformOpsProvider);

  /// Progress is published at most every [_tick] (or each whole percent).
  static const _tick = Duration(milliseconds: 200);

  UpdateRoute routeFor(UpdateInfo info) => updateRouteFor(platform, info);

  /// The one tap. Same release already downloading → nothing; ready → install.
  Future<void> start(UpdateInfo info, {bool autoInstall = false}) async {
    final s = state;
    final same = s.info?.build == info.build && s.info?.downloadUrl == info.downloadUrl;
    if (same && (s is UpdateDownloading || s is UpdateInstalling)) return;
    if (same && (s is UpdateReady || s is UpdateNeedsPermission)) return install();
    if (routeFor(info) == UpdateRoute.openPage) {
      await openPage(info);
      return;
    }
    state = UpdateDownloading(info, total: info.size);
    try {
      final dir = await _ops.downloadDir();
      final name = updateFileName(info);
      _removeOldDownloads(dir, keep: name);
      final watch = Stopwatch()..start();
      var lastPct = -1;
      final file = await ref
          .read(updateDownloaderProvider)
          .download(
            Uri.parse(info.downloadUrl!),
            File('${dir.path}${Platform.pathSeparator}$name'),
            expectedSize: info.size,
            onProgress: (received, total) {
              final pct = (total ?? 0) > 0 ? received * 100 ~/ total! : -1;
              if (pct == lastPct && watch.elapsed < _tick) return;
              lastPct = pct;
              watch.reset();
              if (_isCurrent(info)) state = UpdateDownloading(info, received: received, total: total);
            },
          );
      if (!_isCurrent(info)) return;
      if (info.sha256 != null) await verifyDownload(file, info.sha256!);
      if (!_isCurrent(info)) return;
      state = UpdateReady(info, file);
      if (autoInstall) await install();
    } on Object catch (e) {
      if (_isCurrent(info)) state = UpdateFailed(info, updateErrorAr(e));
    }
  }

  bool _isCurrent(UpdateInfo info) => identical(state.info, info) || (state.info?.build == info.build && state.info?.downloadUrl == info.downloadUrl);

  void _removeOldDownloads(Directory dir, {required String keep}) {
    try {
      if (!dir.existsSync()) return;
      for (final f in dir.listSync().whereType<File>()) {
        final n = f.uri.pathSegments.last;
        if (n != keep && n != '$keep.part') f.deleteSync();
      }
    } on Object {
      // best effort
    }
  }

  /// «إعادة التشغيل» (Windows) / «تثبيت» (Android).
  Future<void> install() async {
    final s = state;
    final (info, file) = switch (s) {
      UpdateReady(:final info, :final file) || UpdateNeedsPermission(:final info, :final file) => (info, file),
      _ => (null, null),
    };
    if (info == null || file == null || _installing) return;
    _installing = true; // sheet and gate may both ask on resume
    try {
      switch (platform) {
        case UpdatePlatform.windows:
          state = UpdateInstalling(info);
          await _ops.runWindowsInstaller(file);
          await _ops.exitApp();
        case UpdatePlatform.android:
          if (!await _ops.canInstallPackages()) {
            state = UpdateNeedsPermission(info, file);
            return;
          }
          state = UpdateInstalling(info);
          final opened = await _ops.openApk(file);
          // Back in the app: cancelled or still on the installer screen → the
          // button stays available.
          state = opened ? UpdateReady(info, file) : UpdateFailed(info, tr('تعذّر فتح شاشة التثبيت'));
        case UpdatePlatform.ios || UpdatePlatform.web || UpdatePlatform.other:
          await openPage(info);
      }
    } on Object catch (e) {
      state = UpdateFailed(info, updateErrorAr(e));
    } finally {
      _installing = false;
    }
  }

  bool _installing = false;

  /// Android: «فتح الإعدادات» of «install unknown apps».
  Future<void> openPermissionSettings() => _ops.openInstallPermissionSettings();

  /// Back from the settings page: allowed now → install straight away.
  Future<void> recheckPermission() async {
    if (state is! UpdateNeedsPermission) return;
    if (await _ops.canInstallPackages()) await install();
  }

  /// Fallback / iOS: the download page (SideStore steps live there).
  Future<void> openPage(UpdateInfo info) async {
    final shop = ref.read(shopConfigProvider);
    try {
      // Web (PWA): the newest build is already on the server; reload this page.
      if (platform == UpdatePlatform.web) {
        await launchUrl(Uri.base.removeFragment(), webOnlyWindowName: '_self');
        return;
      }
      await _ops.openUrl(updateTarget(info, shop.shopId, ios: platform == UpdatePlatform.ios));
    } on Object {
      // nothing else to do
    }
  }

  /// Forget a failed attempt (the next tap starts again; a `.part` resumes).
  void reset() => state = const UpdateIdle();
}

/// Formats bytes as «12.3 م.ب».
String formatMb(int bytes) => tr('{0} م.ب', [(bytes / (1024 * 1024)).toStringAsFixed(1)]);
