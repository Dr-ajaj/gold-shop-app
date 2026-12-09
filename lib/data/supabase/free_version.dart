import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:flutter/services.dart';

import '../contracts.dart';

/// iOS: reads `ExpirationDate` of embedded.mobileprovision through the
/// `goldshop/free_version` channel (ios/Runner/AppDelegate.swift); renew
/// opens SideStore. Android/Windows: unsupported (badge hidden).
class ProvisionFreeVersionService implements FreeVersionService {
  ProvisionFreeVersionService({MethodChannel? channel, this.isIos = false, this.open})
    : _ch = channel ?? const MethodChannel('goldshop/free_version');
  final MethodChannel _ch;
  final bool isIos;

  /// Opens a URL; defaults to the native channel.
  final Future<bool> Function(Uri url)? open;
  bool _hasProfile = true;

  @override
  bool get supported => isIos && _hasProfile;

  @override
  Future<FreeExpiry?> expiry() async {
    if (!isIos) return null;
    try {
      final ms = await _ch.invokeMethod<int>('expirationDate');
      if (ms == null) {
        _hasProfile = false; // App Store / paid build: no profile
        return null;
      }
      return FreeExpiry(expiresAt: DateTime.fromMillisecondsSinceEpoch(ms), now: DateTime.now());
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Starts SideStore's refresh without taps inside SideStore.
  ///
  /// SideStore has no URL that refreshes (its URL handler only knows
  /// `install`, `source`, `pairing`, `certificate`, `appbackupresponse`);
  /// refreshing is exposed as the «Refresh All Apps» App Intent. So we run
  /// the user's one-time Shortcut [kRenewShortcutName] (that single action)
  /// through the Shortcuts x-callback URL: on success it comes back to this
  /// app, on error (e.g. no such shortcut yet) it opens SideStore instead.
  /// Falls back to plain `sidestore://` if Shortcuts can't be opened.
  @override
  Future<bool> renew() async {
    for (final url in [renewShortcutUrl(), Uri.parse('sidestore://')]) {
      try {
        final ok = open != null ? await open!(url) : (await _ch.invokeMethod<bool>('openUrl', url.toString()) ?? false);
        if (ok) return true;
      } catch (_) {}
    }
    return false;
  }
}

/// Name of the one-time Shortcut holding SideStore's «Refresh All Apps».
const kRenewShortcutName = 'تجديد SideStore';

/// `shortcuts://x-callback-url/run-shortcut?name=…&x-success=app.goldshop://free-renewed&x-cancel=app.goldshop://&x-error=sidestore://`
Uri renewShortcutUrl() => Uri(
  scheme: 'shortcuts',
  host: 'x-callback-url',
  path: '/run-shortcut',
  queryParameters: {
    'name': kRenewShortcutName,
    'x-success': 'app.goldshop://free-renewed',
    'x-cancel': 'app.goldshop://',
    'x-error': 'sidestore://',
  },
);

FreeVersionService platformFreeVersion() => ProvisionFreeVersionService(isIos: !kIsWeb && Platform.isIOS);
