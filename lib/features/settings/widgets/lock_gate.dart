import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_core/gold_core.dart' show tx, tr;
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import '../data/app_lock.dart';
import '../settings_providers.dart';
import 'pin_pad.dart';

/// Covers [child] with the lock screen whenever the app lock is engaged.
///
/// Put it once around the whole app (e.g. in `MaterialApp.builder`). It loads the
/// saved lock settings, locks on a cold start and again when the app returns
/// from the background after the grace period.
class AppLockGate extends ConsumerStatefulWidget {
  const AppLockGate({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends ConsumerState<AppLockGate> with WidgetsBindingObserver {
  late final AppLockController _lock = ref.read(appLockProvider);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lock.init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _lock.onLifecycle(state);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _lock,
      builder: (context, _) {
        final covered = !_lock.ready || _lock.locked;
        return Stack(
          fit: StackFit.expand,
          children: [
            ExcludeSemantics(excluding: covered, child: IgnorePointer(ignoring: covered, child: widget.child)),
            if (covered) Positioned.fill(child: _lock.ready ? LockScreen(controller: _lock) : const _Cover()),
          ],
        );
      },
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover();
  @override
  Widget build(BuildContext context) => ColoredBox(color: context.shop.bg);
}

/// The lock screen itself (PIN pad and/or biometric prompt).
class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key, required this.controller});
  final AppLockController controller;

  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  int _err = 0;
  bool _scanning = false;
  String? _msg;

  AppLockController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _countDown();
    // On the web the browser only shows Face ID after a tap, so wait for one there.
    if (_c.config.biometric && !kIsWeb) WidgetsBinding.instance.addPostFrameCallback((_) => _bio());
  }

  Future<void> _bio() async {
    if (_scanning || !mounted) return;
    setState(() {
      _scanning = true;
      _msg = null;
    });
    final ok = await _c.unlockWithBiometric();
    if (mounted && !ok) {
      setState(() {
        _scanning = false;
        _msg = tx('ما تم التحقق، جرّب مرة ثانية', 'لم يتم التحقق، حاول مرة أخرى');
      });
    }
  }

  Future<void> _pin(String pin) async {
    final ok = await _c.unlockWithPin(pin);
    if (!ok && mounted) setState(() => _err++);
    _countDown();
  }

  Timer? _tick;

  /// Refreshes the seconds left while the PIN waits.
  void _countDown() {
    _tick?.cancel();
    if (_c.pinWaitLeft == Duration.zero) return;
    _tick = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_c.pinWaitLeft == Duration.zero) t.cancel();
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final shop = ref.watch(shopConfigProvider);
    final cfg = _c.config;
    final bioLabel = cfg.face ? 'Face ID' : tr('البصمة');
    return Material(
      color: c.bg,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(width: 140, child: Image.asset(shop.logoAsset, errorBuilder: (_, _, _) => const SizedBox(height: 60))),
                const SizedBox(height: 16),
                Text(tx('التطبيق مقفل', 'التطبيق مقفل'), style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 18),
                if (cfg.biometric)
                  GestureDetector(
                    key: const ValueKey('lockBio'),
                    onTap: _bio,
                    child: Container(
                      width: 84,
                      height: 84,
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), border: Border.all(color: c.primary, width: 2)),
                      child: Icon(cfg.face ? Icons.face_outlined : Icons.fingerprint, size: 48, color: c.primaryPress),
                    ),
                  ),
                if (_msg != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_msg!, style: TextStyle(color: c.danger, fontSize: 13))),
                if (cfg.pin) ...[
                  const SizedBox(height: 18),
                  if (_c.pinWaitLeft case final w when w > Duration.zero)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Text(tr('محاولات كثيرة، أعد المحاولة بعد \u2066{0}:{1}\u2069', [w.inMinutes, (w.inSeconds % 60).toString().padLeft(2, '0')]), style: TextStyle(color: c.danger, fontSize: 13)),
                    ),
                  PinPad(onComplete: _pin, errorTick: _err, onBiometric: cfg.biometric ? _bio : null, biometricLabel: bioLabel),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
