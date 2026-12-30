import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';

/// Small persistent strip (same style as the license banner) while the local
/// [WriteLock] refuses data entry: «ما في اتصال من أكتر من 10 أيام…» or «في
/// نسخة أحدث…». Reading keeps working; the strip goes away by itself after
/// the next successful check (sync / update check / sign-in).
///
/// Re-reads the lock every minute and on resume, since the 10-day limit passes
/// without any event. Hidden for the developer and when signed out.
class WriteLockBanner extends ConsumerStatefulWidget {
  const WriteLockBanner({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<WriteLockBanner> createState() => _WriteLockBannerState();
}

class _WriteLockBannerState extends ConsumerState<WriteLockBanner> with WidgetsBindingObserver {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (ref.read(writeLockProvider) != null) {
      _tick = Timer.periodic(const Duration(minutes: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final lock = ref.watch(writeLockProvider);
    if (lock == null) return widget.child;
    ref.watch(writeLockReasonProvider); // rebuild on marks (verified / newer build / grace)
    final auth = ref.watch(authStateProvider).value;
    if (auth == null || auth.status != AuthStatus.signedIn || auth.isDeveloper) return widget.child;
    final reason = lock.reason;
    if (!reason.locked) return widget.child;
    final c = context.shop;
    return Column(
      children: [
        Material(
          key: const ValueKey('writeLockBanner'),
          color: c.dark ? c.soft : c.value,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Icon(switch (reason) { WriteLockReason.outdated => Icons.system_update_alt_rounded, WriteLockReason.devAccess => Icons.lock_outline_rounded, _ => Icons.wifi_off_rounded }, size: 18, color: c.primary),
                  const SizedBox(width: 8),
                  Expanded(child: Text(reason.messageAr, style: TextStyle(color: c.dark ? c.text : c.bg, fontSize: 13, height: 1.4))),
                ],
              ),
            ),
          ),
        ),
        Expanded(child: MediaQuery.removePadding(context: context, removeTop: true, child: widget.child)),
      ],
    );
  }
}
