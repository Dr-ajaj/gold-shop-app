import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:gold_core/gold_core.dart' show tx, tr;

/// GitHub Pages root of the distribution site (`distribution/` is published
/// as the root of the organisation site).
const kPagesBase = 'https://dr-ajaj.github.io';

/// Public path of a shop on the site: the shop id without underscores
/// (`dar_dahab` → `dardahab`); pages.yml publishes `distribution/<id>` there.
String pagesSlug(String shopId) => shopId.replaceAll('_', '').toLowerCase();

/// `https://…/<slug>/latest.json` (source: `distribution/<shop>/latest.json`).
Uri latestJsonUrl(String shopId) => Uri.parse('$kPagesBase/${pagesSlug(shopId)}/latest.json');

/// Download page of a shop (also the QR in حول التطبيق).
String downloadPageUrl(String shopId) => '$kPagesBase/${pagesSlug(shopId)}/';

/// Staff invite link: `…/<shop>/?join=<code>`.
String inviteUrl(String shopId, String code) => '${downloadPageUrl(shopId)}?join=$code';

@immutable
class UpdateInfo {
  const UpdateInfo({
    required this.version,
    this.build = 0,
    this.minBuild,
    this.mandatory = true,
    this.releasePage,
    this.pageUrl,
    this.downloadUrl,
    this.size,
    this.sha256,
  });
  final String version;

  /// Build number (pubspec `+N`) of the newest release; 0 when the manifest
  /// has none. A running build below it sees the soft «تحديث جديد» dot.
  final int build;

  /// Oldest build still allowed to work (`min_build` of latest.json); null =
  /// the manifest has none (older manifests), which means [build].
  final int? minBuild;

  /// The running build is below [minBuild] (a REQUIRED «إجباري» release is
  /// missing): the «تحديث مطلوب» gate covers the app and data entry locks.
  /// False for an OPTIONAL «عادي» release: dot + sheet only, the app keeps
  /// working.
  final bool mandatory;

  /// [minBuild], or [build] when the manifest has none.
  int get requiredBuild => minBuild ?? build;
  final String? releasePage;
  final String? pageUrl;

  /// Direct link for this platform when the release has one.
  final String? downloadUrl;

  /// Bytes of [downloadUrl] (`platforms.<p>.size`) when the manifest has it;
  /// the in-app updater checks the finished download against it.
  final int? size;

  /// SHA-256 of [downloadUrl] (hex) when the manifest has it: a file that
  /// does not match is thrown away and never installed.
  final String? sha256;
}

sealed class UpdateResult {
  const UpdateResult();
}

class UpdateAvailable extends UpdateResult {
  const UpdateAvailable(this.info);
  final UpdateInfo info;
}

class UpToDate extends UpdateResult {
  const UpToDate(this.version, {this._comingSoon});
  final String version;

  /// Arabic one-liners from `latest.json` `coming_soon` (what is being cooked), or the fallback list.
  List<String> get comingSoon => _comingSoon ?? kComingSoonFallback;
  final List<String>? _comingSoon;
}

/// Shown when `latest.json` has no (or an empty) `coming_soon` list.
List<String> get kComingSoonFallback => [
  tr('تسجيل الدخول بحساب Google'),
  tr('الديون المستقلة ودفعاتها بالصندوق'),
];

/// The `coming_soon` array of latest.json (strings only), fallback when absent/empty.
List<String> parseComingSoon(Object? v) {
  final l = [if (v is List) for (final x in v) if (x is String && x.trim().isNotEmpty) x.trim()];
  return l.isEmpty ? kComingSoonFallback : l;
}

/// Nothing published yet (version 0.0.0) or the file is unreadable/offline.
class UpdateUnknown extends UpdateResult {
  const UpdateUnknown(this.reasonAr);
  final String reasonAr;
}

/// Compares dotted versions (`1.2.3`, a `+build` or `-pre` suffix is ignored); true when [a] > [b].
bool isNewerVersion(String a, String b) {
  List<int> parts(String v) => v
      .split(RegExp(r'[+-]'))
      .first
      .split('.')
      .map((x) => int.tryParse(x.trim()) ?? 0)
      .toList();
  final pa = parts(a), pb = parts(b);
  for (var i = 0; i < 3; i++) {
    final x = i < pa.length ? pa[i] : 0, y = i < pb.length ? pb[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}

/// Whether the published release is newer than the running app.
///
/// Build numbers decide (they only ever increase; the visible version was
/// reset to 1.0.0 at build 12). Only when either build is unknown (0) the
/// dotted versions are compared.
bool isNewerRelease({required int remoteBuild, required int currentBuild, required String remoteVersion, required String currentVersion}) {
  if (remoteBuild > 0 && currentBuild > 0) return remoteBuild > currentBuild;
  return isNewerVersion(remoteVersion, currentVersion);
}

/// `min_build` of a manifest entry: the platform's, else the top-level one,
/// else (manifests from before optional releases) the newest [build]. Never
/// above [build] (a release cannot require a build that is not published).
int minBuildOf({required Object? platformMin, required Object? topMin, required int build}) {
  final raw = platformMin ?? topMin;
  if (raw == null) return build;
  final v = buildOf(raw);
  if (v <= 0) return build; // unreadable → as before (the newest build)
  return build > 0 && v > build ? build : v;
}

/// Whether the running build must update (gate + write lock): it is below
/// [minBuild]. With an unknown running build (0) only a release that is
/// itself required ([minBuild] reaches [build]) forces.
bool isRequiredUpdate({required int minBuild, required int build, required int currentBuild}) =>
    currentBuild > 0 ? minBuild > currentBuild : minBuild >= build;

/// `12`, `"12"` → 12; anything else → 0.
int buildOf(Object? v) => v is int ? v : (v is num ? v.toInt() : int.tryParse('${v ?? ''}'.trim()) ?? 0);

typedef JsonFetcher = Future<String> Function(Uri url);

Future<String> _httpGet(Uri url) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final req = await client.getUrl(url);
    final res = await req.close().timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}', uri: url);
    return await utf8.decodeStream(res);
  } finally {
    client.close(force: true);
  }
}

/// Reads `latest.json` and says whether a newer build exists, and whether it
/// is required for this build (`min_build`) or optional.
class UpdateChecker {
  UpdateChecker({JsonFetcher? fetch, this.platformKey}) : _fetch = fetch ?? _httpGet;
  final JsonFetcher _fetch;

  /// `android` / `ios` / `windows`; derived from the platform when null.
  final String? platformKey;

  String get _platform =>
      platformKey ??
      (kIsWeb
          ? 'web'
          : Platform.isAndroid
          ? 'android'
          : Platform.isIOS
          ? 'ios'
          : Platform.isWindows
          ? 'windows'
          : 'android');

  /// `platforms.<p>.version` is kept for apps up to 1.2.7 (they compare it as
  /// a dotted version); this build reads `display_version` / `build`.
  Future<UpdateResult> check({required String shopId, required String currentVersion, int currentBuild = 0}) async {
    try {
      final raw = await _fetch(latestJsonUrl(shopId));
      final j = (jsonDecode(raw) as Map).cast<String, Object?>();
      final platforms = (j['platforms'] as Map?)?.cast<String, Object?>() ?? const {};
      final mine = (platforms[_platform] as Map?)?.cast<String, Object?>() ?? const {};
      final version = ((mine['display_version'] as String?) ?? (j['version'] as String?) ?? (mine['version'] as String?) ?? '0.0.0');
      final build = buildOf(mine['build'] ?? j['build']);
      final minBuild = minBuildOf(platformMin: mine['min_build'], topMin: j['min_build'], build: build);
      final url = (mine['installer_url'] ?? mine['url']) as String?;
      final size = buildOf(mine['size']);
      if (version == '0.0.0') return UpdateUnknown(tx('لا يوجد إصدار منشور بعد', 'لا يوجد إصدار منشور بعد'));
      if (!isNewerRelease(remoteBuild: build, currentBuild: currentBuild, remoteVersion: version, currentVersion: currentVersion)) {
        return UpToDate(currentVersion, comingSoon: parseComingSoon(j['coming_soon']));
      }
      return UpdateAvailable(
        UpdateInfo(
          version: version,
          build: build,
          minBuild: minBuild,
          mandatory: isRequiredUpdate(minBuild: minBuild, build: build, currentBuild: currentBuild),
          releasePage: j['release_page'] as String?,
          pageUrl: j['page_url'] as String?,
          downloadUrl: url,
          size: size > 0 ? size : null,
          sha256: mine['sha256'] as String?,
        ),
      );
    } on Object {
      return UpdateUnknown(tx('تعذّر الاتصال، جرّب لاحقاً', 'تعذّر الاتصال، حاول لاحقاً'));
    }
  }
}
