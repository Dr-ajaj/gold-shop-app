import 'dart:io';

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

  @override
  Future<bool> renew() async {
    final url = Uri.parse('sidestore://');
    try {
      if (open != null) return await open!(url);
      return await _ch.invokeMethod<bool>('openUrl', url.toString()) ?? false;
    } catch (_) {
      return false;
    }
  }
}

FreeVersionService platformFreeVersion() => ProvisionFreeVersionService(isIos: Platform.isIOS);
