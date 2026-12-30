/// The camera of «قراءة الباركود» (Android, iPhone and the browser). Windows
/// has no camera reader: a USB / Bluetooth reader or typing is used there.
library;

import 'package:gold_core/gold_core.dart' show tr;
import 'package:gold_shop_app/data/models/home_shop.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'camera_video_io.dart' if (dart.library.js_interop) 'camera_video_web.dart';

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

/// The browser fix of the Saudi base (2026-12-30): the camera opens once the
/// sheet stands still, and a video the page paused plays again. Dar Dahab
/// keeps the scanner as it was.
bool get _webFix => kIsWeb && HomeShop.saudi;

class _CodeCameraState extends State<CodeCamera> {
  Timer? _keep;
  ModalRoute<Object?>? _route;
  bool _asked = false;

  /// The size of the box the picture fills (web, Saudi base).
  Size _box = Size.zero;

  @override
  void initState() {
    super.initState();
    if (_webFix) {
      _keep = Timer.periodic(const Duration(milliseconds: 600), (_) => resumeCameraVideos());
      _camera.addListener(_fitPicture);
    }
  }

  /// The browser's picture was invisible (2026-12-30: white box, while the
  /// camera ran and codes were read). mobile_scanner sizes its picture once,
  /// from the video's own width and height read just after it starts to play;
  /// Chrome on Android can still report 0 × 0 then, and the picture stays a
  /// box of no size for good. Here the picture always takes the size of its
  /// box: the video itself fills it (`object-fit: cover`), so nothing else
  /// changes, and there is no scaling of the browser element either.
  void _fitPicture() {
    final v = _camera.value;
    if (!v.isRunning || _box.isEmpty) return;
    final landscape = v.deviceOrientation == DeviceOrientation.landscapeLeft || v.deviceOrientation == DeviceOrientation.landscapeRight;
    final want = landscape ? _box.flipped : _box;
    if (v.size == want) return;
    _camera.value = v.copyWith(size: want, error: v.error);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_webFix || _asked) return;
    final r = ModalRoute.of(context);
    final a = r?.animation;
    if (a == null || a.status == AnimationStatus.completed) return _startSoon();
    if (_route == null) {
      _route = r;
      a.addStatusListener(_settled);
    }
  }

  void _settled(AnimationStatus s) {
    if (s != AnimationStatus.completed) return;
    _route?.animation?.removeStatusListener(_settled);
    _startSoon();
  }

  void _startSoon() {
    if (_asked) return;
    _asked = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_camera.start().catchError((Object _) {}));
    });
  }

  late final _camera = MobileScannerController(
    autoStart: !_webFix,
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
    _keep?.cancel();
    if (_webFix) _camera.removeListener(_fitPicture);
    _route?.animation?.removeStatusListener(_settled);
    unawaited(_camera.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_webFix) return _scanner(context);
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        if (size.isFinite && size != _box) {
          _box = size;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _fitPicture();
          });
        }
        return _scanner(context);
      },
    );
  }

  Widget _scanner(BuildContext context) => MobileScanner(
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
