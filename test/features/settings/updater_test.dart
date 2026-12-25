import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/app/app.dart';
import 'package:gold_shop_app/app/router.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/widgets/header_chips.dart' as hdr;
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart';
import 'package:gold_shop_app/features/settings/data/app_lock.dart';
import 'package:gold_shop_app/features/settings/data/app_updater.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/data/update_service.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:gold_shop_app/features/settings/updater_providers.dart';
import 'package:material_ui/material_ui.dart';

final _shop = ShopConfig.fromJson('dar_dahab', (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>());

const _apk = UpdateInfo(version: '1.3.0', build: 14, pageUrl: 'https://p/dardahab/', downloadUrl: 'https://p/dardahab/dl/dar_dahab-1.3.0.apk', size: 6);
const _exe = UpdateInfo(version: '1.3.0', build: 14, pageUrl: 'https://p/dardahab/', downloadUrl: 'https://p/dardahab/dl/dar_dahab-1.3.0-setup.exe', size: 6);

/// Records every platform side effect.
class _FakeOps implements UpdatePlatformOps {
  _FakeOps(this.dir);
  final Directory dir;
  bool canInstall = true;
  final calls = <String>[];
  File? installed;

  @override
  Future<Directory> downloadDir() async => dir;
  @override
  Future<void> runWindowsInstaller(File installer) async {
    calls.add('installer');
    installed = installer;
  }

  @override
  Future<void> exitApp() async => calls.add('exit');
  @override
  Future<bool> canInstallPackages() async => canInstall;
  @override
  Future<void> openInstallPermissionSettings() async => calls.add('settings');
  @override
  Future<bool> openApk(File apk) async {
    calls.add('apk');
    installed = apk;
    return true;
  }

  @override
  Future<bool> openUrl(String url) async {
    calls.add('url:$url');
    return true;
  }
}

/// Writes [bytes] to the destination; [gate] holds it mid-way when given.
class _FakeDownloader implements UpdateDownloader {
  _FakeDownloader({this.error, this.gate});
  static const bytes = [1, 2, 3, 4, 5, 6];
  final Object? error;
  final Completer<void>? gate;
  int calls = 0;

  @override
  Future<File> download(Uri url, File dest, {int? expectedSize, DownloadProgress? onProgress}) async {
    calls++;
    onProgress?.call(0, expectedSize);
    if (gate != null) {
      onProgress?.call(bytes.length ~/ 2, expectedSize);
      await gate!.future;
    }
    if (error != null) throw error!;
    dest.writeAsBytesSync(bytes);
    onProgress?.call(bytes.length, expectedSize);
    return dest;
  }
}

ProviderContainer _container(UpdatePlatform p, _FakeOps ops, UpdateDownloader dl) {
  final c = ProviderContainer(
    overrides: [
      shopConfigProvider.overrideWithValue(_shop),
      updatePlatformProvider.overrideWithValue(p),
      updatePlatformOpsProvider.overrideWithValue(ops),
      updateDownloaderProvider.overrideWithValue(dl),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('upd'));
  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  group('rules', () {
    test('badge only while the forced gate is not covering the app', () {
      expect(updateBadgeVisible(null, forcedBlocking: false), isFalse);
      expect(updateBadgeVisible(_apk, forcedBlocking: true), isFalse);
      expect(updateBadgeVisible(_apk, forcedBlocking: false), isTrue);
      // Lock rules unchanged: a known newer build blocks unless «مهلة» runs.
      expect(forcedUpdateBlocks(_apk, graceActive: false), isTrue);
      expect(forcedUpdateBlocks(_apk, graceActive: true), isFalse);
      expect(forcedUpdateBlocks(null, graceActive: false), isFalse);
      // OPTIONAL release (this build ≥ min_build): never blocks, the dot shows.
      const optional = UpdateInfo(version: '1.3.1', build: 15, minBuild: 14, mandatory: false);
      expect(forcedUpdateBlocks(optional, graceActive: false), isFalse);
      expect(updateBadgeVisible(optional, forcedBlocking: false), isTrue);
    });

    test('providers: optional → badge only; required → gate', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      c.read(knownUpdateProvider.notifier).note(const UpdateAvailable(UpdateInfo(version: '1.3.1', build: 15, minBuild: 14, mandatory: false)));
      expect(c.read(forcedUpdateProvider), isNull);
      expect(c.read(updateBadgeProvider), isTrue);
      c.read(knownUpdateProvider.notifier).note(const UpdateAvailable(UpdateInfo(version: '1.3.1', build: 15, minBuild: 15)));
      expect(c.read(forcedUpdateProvider)?.build, 15);
      expect(c.read(updateBadgeProvider), isFalse);
    });

    test('platform selection', () {
      expect(updatePlatformOf(TargetPlatform.android), UpdatePlatform.android);
      expect(updatePlatformOf(TargetPlatform.windows), UpdatePlatform.windows);
      expect(updatePlatformOf(TargetPlatform.iOS), UpdatePlatform.ios);
      expect(updatePlatformOf(TargetPlatform.macOS), UpdatePlatform.other);
      expect(updateRouteFor(UpdatePlatform.android, _apk), UpdateRoute.downloadAndInstall);
      expect(updateRouteFor(UpdatePlatform.windows, _exe), UpdateRoute.downloadAndInstall);
      // Portable zip only (no installer): cannot install silently → page.
      expect(updateRouteFor(UpdatePlatform.windows, const UpdateInfo(version: '1', downloadUrl: 'https://p/a-windows.zip')), UpdateRoute.openPage);
      expect(updateRouteFor(UpdatePlatform.android, _exe), UpdateRoute.openPage);
      expect(updateRouteFor(UpdatePlatform.android, const UpdateInfo(version: '1')), UpdateRoute.openPage);
      expect(updateRouteFor(UpdatePlatform.ios, _apk), UpdateRoute.openPage);
      expect(updateRouteFor(UpdatePlatform.other, _exe), UpdateRoute.openPage);
      expect(updateFileName(_exe), 'dar_dahab-1.3.0-setup.exe');
      expect(updateFileName(const UpdateInfo(version: '1', build: 9)), 'update-9');
      expect(windowsInstallerArgs, containsAll(['/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CLOSEAPPLICATIONS', '/RELAUNCH=1']));
    });

    test('manifest size reaches UpdateInfo; the published Windows entry is the installer', () async {
      final today = File('distribution/dar_dahab/latest.json').readAsStringSync();
      final r = await UpdateChecker(platformKey: 'windows', fetch: (_) async => today).check(shopId: 'dar_dahab', currentVersion: '1.0.0', currentBuild: 1);
      final info = (r as UpdateAvailable).info;
      final win = ((jsonDecode(today) as Map)['platforms'] as Map)['windows'] as Map;
      expect(info.size, win['size']);
      expect(info.downloadUrl, win['installer_url']);
      expect(updateRouteFor(UpdatePlatform.windows, info), UpdateRoute.downloadAndInstall);
    });

    test('installer.iss relaunches after a silent update and keeps the icon', () {
      final iss = File('distribution/windows/installer.iss').readAsStringSync();
      expect(iss, contains('Check: RelaunchAfterUpdate'));
      expect(iss, contains("{param:RELAUNCH|0}"));
      expect(iss, contains('SetupIconFile='));
      expect(iss, contains('UninstallDisplayIcon={app}\\{#AppExe}'));
      expect(iss, contains('ie4uinit.exe'));
      // The app's data is never inside the install folder.
      expect(File('lib/data/sync/device_store_io.dart').readAsStringSync(), contains('getApplicationSupportDirectory()'));
    });

    test('Windows icon has every size', () {
      final b = File('windows/runner/resources/app_icon.ico').readAsBytesSync();
      final n = b[4] | (b[5] << 8);
      final sizes = [for (var i = 0; i < n; i++) b[6 + i * 16] == 0 ? 256 : b[6 + i * 16]]..sort();
      expect(sizes, [16, 24, 32, 48, 64, 128, 256]);
    });
  });

  group('flow', () {
    test('Windows: background download, then restart = silent installer + exit', () async {
      final ops = _FakeOps(tmp);
      final gate = Completer<void>();
      final c = _container(UpdatePlatform.windows, ops, _FakeDownloader(gate: gate));
      final run = c.read(appUpdaterProvider.notifier).start(_exe);
      await Future<void>.delayed(Duration.zero);
      final mid = c.read(appUpdaterProvider);
      expect(mid, isA<UpdateDownloading>());
      expect((mid as UpdateDownloading).fraction, .5);
      // A second tap while downloading does not start another download.
      await c.read(appUpdaterProvider.notifier).start(_exe);
      gate.complete();
      await run;
      final ready = c.read(appUpdaterProvider);
      expect(ready, isA<UpdateReady>());
      expect((ready as UpdateReady).file.path, endsWith('dar_dahab-1.3.0-setup.exe'));
      expect(ops.calls, isEmpty); // waits for «إعادة التشغيل»
      await c.read(appUpdaterProvider.notifier).install();
      expect(ops.calls, ['installer', 'exit']);
      expect(c.read(appUpdaterProvider), isA<UpdateInstalling>());
    });

    test('forced gate (autoInstall): download then install right away', () async {
      final ops = _FakeOps(tmp);
      final c = _container(UpdatePlatform.windows, ops, _FakeDownloader());
      await c.read(appUpdaterProvider.notifier).start(_exe, autoInstall: true);
      expect(ops.calls, ['installer', 'exit']);
    });

    test('Android: missing «install unknown apps» → settings, then installs on return', () async {
      final ops = _FakeOps(tmp)..canInstall = false;
      final c = _container(UpdatePlatform.android, ops, _FakeDownloader());
      final ctl = c.read(appUpdaterProvider.notifier);
      await ctl.start(_apk);
      await ctl.install();
      expect(c.read(appUpdaterProvider), isA<UpdateNeedsPermission>());
      await ctl.openPermissionSettings();
      await ctl.recheckPermission(); // still off: nothing happens
      expect(ops.calls, ['settings']);
      ops.canInstall = true;
      await ctl.recheckPermission();
      expect(ops.calls, ['settings', 'apk']);
      expect(ops.installed!.path, endsWith('dar_dahab-1.3.0.apk'));
      // Back from the system installer (e.g. cancelled): can tap again.
      expect(c.read(appUpdaterProvider), isA<UpdateReady>());
    });

    test('iOS opens the SideStore page, no download', () async {
      final ops = _FakeOps(tmp);
      final dl = _FakeDownloader();
      final c = _container(UpdatePlatform.ios, ops, dl);
      await c.read(appUpdaterProvider.notifier).start(_apk);
      expect(dl.calls, 0);
      expect(ops.calls, ['url:https://p/dardahab/']);
      expect(c.read(appUpdaterProvider), isA<UpdateIdle>());
    });

    test('failure: message, retry and the download-page fallback', () async {
      final ops = _FakeOps(tmp);
      final c = _container(UpdatePlatform.android, ops, _FakeDownloader(error: const SocketException('down')));
      await c.read(appUpdaterProvider.notifier).start(_apk);
      final f = c.read(appUpdaterProvider);
      expect(f, isA<UpdateFailed>());
      expect((f as UpdateFailed).messageAr, contains('الاتصال'));
      await c.read(appUpdaterProvider.notifier).openPage(_apk);
      expect(ops.calls, ['url:https://p/dardahab/dl/dar_dahab-1.3.0.apk']);
    });

    test('older downloads are removed', () async {
      File('${tmp.path}/dar_dahab-1.2.9.apk').writeAsStringSync('old');
      final c = _container(UpdatePlatform.android, _FakeOps(tmp), _FakeDownloader());
      await c.read(appUpdaterProvider.notifier).start(_apk);
      expect(tmp.listSync().map((e) => e.uri.pathSegments.last), ['dar_dahab-1.3.0.apk']);
    });

    test('known update follows the checks', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final k = c.read(knownUpdateProvider.notifier);
      k.note(const UpdateAvailable(_apk));
      expect(c.read(knownUpdateProvider), same(_apk));
      k.note(const UpdateUnknown('offline'));
      expect(c.read(knownUpdateProvider), same(_apk)); // a failed check changes nothing
      k.note(const UpToDate('1.3.0'));
      expect(c.read(knownUpdateProvider), isNull);
    });
  });

  group('HttpUpdateDownloader', () {
    late HttpServer server;
    final payload = List<int>.generate(100000, (i) => i % 251);
    var honourRange = true;
    final ranges = <String?>[];

    setUp(() async {
      honourRange = true;
      ranges.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final range = req.headers.value(HttpHeaders.rangeHeader);
        ranges.add(range);
        final m = range == null ? null : RegExp(r'bytes=(\d+)-').firstMatch(range);
        if (m != null && honourRange) {
          final from = int.parse(m.group(1)!);
          req.response.statusCode = HttpStatus.partialContent;
          req.response.contentLength = payload.length - from;
          req.response.add(payload.sublist(from));
        } else {
          req.response.contentLength = payload.length;
          req.response.add(payload);
        }
        await req.response.close();
      });
    });
    tearDown(() => server.close(force: true));

    Uri url() => Uri.parse('http://127.0.0.1:${server.port}/a.apk');
    // The widget-test binding answers 400 to every request of a default
    // HttpClient; talk to the local server with a real one.
    HttpUpdateDownloader dl() => HttpUpdateDownloader(client: () => _RealHttp().createHttpClient(null));

    test('downloads, reports progress and checks the size', () async {
      final seen = <int>[];
      final f = await dl().download(url(), File('${tmp.path}/a.apk'), expectedSize: payload.length, onProgress: (r, t) {
        seen.add(r);
        expect(t, payload.length);
      });
      expect(f.readAsBytesSync(), payload);
      expect(seen.last, payload.length);
      expect(File('${tmp.path}/a.apk.part').existsSync(), isFalse);
    });

    test('resumes an interrupted download with a Range request', () async {
      File('${tmp.path}/a.apk.part').writeAsBytesSync(payload.sublist(0, 40000));
      final f = await dl().download(url(), File('${tmp.path}/a.apk'), expectedSize: payload.length);
      expect(ranges, ['bytes=40000-']);
      expect(f.readAsBytesSync(), payload);
    });

    test('server ignoring Range: starts over', () async {
      honourRange = false;
      File('${tmp.path}/a.apk.part').writeAsBytesSync(payload.sublist(0, 40000));
      final f = await dl().download(url(), File('${tmp.path}/a.apk'), expectedSize: payload.length);
      expect(f.readAsBytesSync(), payload);
    });

    test('wrong size fails and keeps nothing installable', () async {
      final dest = File('${tmp.path}/a.apk');
      await expectLater(dl().download(url(), dest, expectedSize: payload.length + 5), throwsA(isA<UpdateDownloadException>()));
      expect(dest.existsSync(), isFalse);
    });

    test('an already finished download is reused', () async {
      File('${tmp.path}/a.apk').writeAsBytesSync(payload);
      await dl().download(url(), File('${tmp.path}/a.apk'), expectedSize: payload.length);
      expect(ranges, isEmpty);
    });
  });

  group('widgets', () {
    Future<void> settle(WidgetTester t) async {
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    /// Owner signed in; [grace] = developer «مهلة» running (gate steps aside).
    Future<(_FakeOps, Completer<void>)> pump(WidgetTester t, {required bool grace, Size size = const Size(393, 852)}) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final b = FakeBackend(signedInAs: Role.owner);
      final lock = WriteLock(store: MemoryStore(), clock: b.clock, currentBuild: 13);
      await t.runAsync(lock.load);
      if (grace) await t.runAsync(() => lock.setGrace(b.clock.now().add(const Duration(days: 3))));
      b.writeLock = lock;
      final ops = _FakeOps(tmp);
      final gate = Completer<void>();
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            shopConfigProvider.overrideWithValue(_shop),
            lockStoreProvider.overrideWithValue(InMemoryLockStore()),
            biometricProvider.overrideWithValue(_NoBiometric()),
            dataBackendProvider.overrideWithValue(DataBackend.fake(b)),
            appVersionProvider.overrideWithValue('1.2.9'),
            appBuildProvider.overrideWithValue(13),
            updateCheckerProvider.overrideWithValue(
              UpdateChecker(
                platformKey: 'android',
                fetch: (_) async => '{"version":"1.3.0","build":14,"page_url":"https://p/dardahab/","platforms":{"android":{"display_version":"1.3.0","build":14,"url":"https://p/dardahab/dl/dar_dahab-1.3.0.apk","size":6}}}',
              ),
            ),
            updatePlatformProvider.overrideWithValue(UpdatePlatform.android),
            updatePlatformOpsProvider.overrideWithValue(ops),
            updateDownloaderProvider.overrideWithValue(_FakeDownloader(gate: gate)),
            // Android: no free-build (iOS) badge next to the update chip.
            hdr.freeExpiryProvider.overrideWith((ref) async => null),
          ],
          child: GoldShopApp(router: buildRouter(auth: b.auth)),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump(const Duration(milliseconds: 100));
      }
      return (ops, gate);
    }

    testWidgets('grace: dot on the settings tab + header chip; sheet downloads in the background', (t) async {
      final (ops, gate) = await pump(t, grace: true);
      expect(find.byKey(const ValueKey('updateRequired')), findsNothing);
      expect(find.byKey(const ValueKey('updateBadgeDot')), findsOneWidget);
      expect(find.byKey(const ValueKey('updateChip')), findsOneWidget);
      expect(find.text('تحديث جديد'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('updateChip')));
      await settle(t);
      expect(find.byKey(const ValueKey('updateSheet')), findsOneWidget);
      expect(find.text('v1.2.9  ←  v1.3.0'), findsOneWidget);
      await t.tap(find.text('حدّث'));
      await t.pump();
      expect(find.byKey(const ValueKey('updateProgress')), findsOneWidget);
      expect(find.text('50%'), findsOneWidget);
      // Close the sheet: the header chip keeps showing the progress.
      await t.tap(find.text('إخفاء'));
      await settle(t);
      expect(find.text('جارٍ التنزيل \u206650%\u2069'), findsOneWidget);

      gate.complete();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump();
      expect(find.text('التحديث جاهز'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('updateChip')));
      await settle(t);
      await t.tap(find.text('التحديث جاهز — تثبيت'));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump();
      expect(ops.calls, ['apk']);
    });

    testWidgets('no grace: the forced gate blocks, no badge; its button downloads and installs', (t) async {
      final (ops, gate) = await pump(t, grace: false);
      expect(find.byKey(const ValueKey('updateRequired')), findsOneWidget);
      expect(find.byKey(const ValueKey('updateBadgeDot')), findsNothing);
      expect(find.byKey(const ValueKey('updateChip')), findsNothing);
      await t.tap(find.text('تحديث التطبيق'));
      await t.pump();
      expect(find.byKey(const ValueKey('updateProgress')), findsOneWidget);
      gate.complete();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump();
      expect(ops.calls, ['apk']); // installed without a second tap
      expect(find.byKey(const ValueKey('updateRequired')), findsOneWidget); // still locked until the new build runs
    });

    testWidgets('desktop: the side panel carries the dot', (t) async {
      await pump(t, grace: true, size: const Size(1440, 900));
      expect(find.byKey(const ValueKey('desktopPanel')), findsOneWidget);
      expect(find.byKey(const ValueKey('updateBadgeDot')), findsOneWidget);
    });
  });
}

class _NoBiometric implements BiometricAuth {
  @override
  Future<Set<BiometricKind>> available() async => {};
  @override
  Future<bool> authenticate(String reasonAr) async => false;
}

class _RealHttp extends HttpOverrides {}
