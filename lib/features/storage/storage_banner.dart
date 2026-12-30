import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/data.dart';
import 'storage_providers.dart';

/// Strip at the top (owner / developer only) once the server is 80 % full;
/// stronger wording at 90 %. Re-checks every 6 hours and on resume.
class StorageBanner extends ConsumerStatefulWidget {
  const StorageBanner({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<StorageBanner> createState() => _StorageBannerState();
}

class _StorageBannerState extends ConsumerState<StorageBanner> with WidgetsBindingObserver {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tick = Timer.periodic(const Duration(hours: 6), (_) => ref.invalidate(storageStatusProvider));
  }

  @override
  void dispose() {
    _tick?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) ref.invalidate(storageStatusProvider);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(storageStatusProvider).value;
    if (s == null || s.level == StorageLevel.ok) return widget.child;
    final c = context.shop;
    final crit = s.level == StorageLevel.critical;
    return Column(
      children: [
        Material(
          key: const ValueKey('storageBanner'),
          color: c.dark ? c.soft : c.value,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Icon(Icons.storage_rounded, size: 18, color: crit ? c.danger : c.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tx('${crit ? 'مساحة السيرفر شبه ممتلئة' : 'مساحة السيرفر قربت تمتلي'} (\u2066${s.pct.toStringAsFixed(0)}%\u2069). '
                      'الإعدادات ← مساحة السيرفر.', '${crit ? 'مساحة الخادم شبه ممتلئة' : 'أوشكت مساحة الخادم على الامتلاء'} (\u2066${s.pct.toStringAsFixed(0)}%\u2069). '
                      'الإعدادات ← مساحة الخادم.'),
                      style: TextStyle(color: c.dark ? c.text : c.bg, fontSize: 13, height: 1.4),
                    ),
                  ),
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
