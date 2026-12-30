/// The camera of «قراءة الباركود» (Android, iPhone and the browser). Windows
/// has no camera reader: a USB / Bluetooth reader or typing is used there.
library;

import 'package:gold_core/gold_core.dart' show tr;
import 'package:gold_shop_app/data/models/home_shop.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

typedef CodeCameraBuilder = Widget Function(ValueChanged<String> onCode);

/// Null = no camera on this system (tests and previews override it).
final codeCameraProvider = Provider<CodeCameraBuilder?>((ref) {
  final has = kIsWeb || defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;
  return has ? (onCode) => CodeCamera(onCode: onCode) : null;
});

class CodeCamera extends StatefulWidget {
  const CodeCamera({super.key, required this.onCode});
  final ValueChanged<String> onCode;

  @override
  State<CodeCamera> createState() => _CodeCameraState();
}

class _CodeCameraState extends State<CodeCamera> {
  late final _camera = MobileScannerController(
    // The kinds printed on tags, so the reader never settles for a stray one.
    formats: const [BarcodeFormat.qrCode, BarcodeFormat.dataMatrix, BarcodeFormat.code128, BarcodeFormat.code39, BarcodeFormat.code93, BarcodeFormat.ean13, BarcodeFormat.ean8, BarcodeFormat.upcA, BarcodeFormat.itf14],
  );
  bool _done = false;

  void _read(BarcodeCapture c) {
    if (_done) return;
    // Two codes in view: wait until one is alone, never guess which.
    final codes = {for (final b in c.barcodes) if ((b.rawValue ?? '').trim().isNotEmpty) b.rawValue!};
    if (codes.length != 1) return;
    _done = true;
    widget.onCode(codes.single);
  }

  @override
  void dispose() {
    unawaited(_camera.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MobileScanner(
    controller: _camera,
    onDetect: _read,
    placeholderBuilder: (_) => const ColoredBox(color: Color(0xFF1C1A17)),
    errorBuilder: (context, e) => ColoredBox(
      color: context.shop.soft,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                e.errorCode == MobileScannerErrorCode.permissionDenied ? tr('اسمح للتطبيق باستخدام الكاميرا من إعدادات الجهاز') : tr('الكاميرا غير متاحة'),
                textAlign: TextAlign.center,
                style: TextStyle(color: context.shop.label),
              ),
              // The browser's own reason, small (Saudi base on the web): what
              // to send the developer when the camera does not open there.
              if (kIsWeb && HomeShop.saudi)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '${e.errorCode.name}${e.errorDetails?.message == null ? '' : ' · ${e.errorDetails!.message}'}',
                    key: const ValueKey('cameraWhy'),
                    textAlign: TextAlign.center,
                    textDirection: TextDirection.ltr,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: context.shop.label, fontSize: 11),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
