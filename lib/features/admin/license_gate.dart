import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/settings/widgets/kit.dart';

/// `yyyy-MM-dd` as `d/M/yyyy`.
String licenseDateAr(String ymd) {
  final p = ymd.split('-');
  return p.length == 3 ? '${int.parse(p[2])}/${int.parse(p[1])}/${p[0]}' : ymd;
}

/// «الترخيص بينتهي بعد 3 أيام (31/12/2026)».
String expiryBannerAr(LicenseCheck chk, LicenseInfo info) {
  final d = chk.daysLeft ?? 0;
  final when = switch (d) {
    0 => 'اليوم',
    1 => 'بكرا',
    2 => 'بعد يومين',
    _ => 'بعد ${d <= 10 ? '$d أيام' : '$d يوم'}',
  };
  final date = info.until == null ? '' : ' (${licenseDateAr(info.until!)})';
  return 'الترخيص بينتهي $when$date — تواصل مع المطوّر للتجديد';
}

/// Locks the app for a signed-in member when the shop license is suspended,
/// expired or unverified for longer than the offline grace; shows the owner a
/// banner in the last [licenseWarnDays] days. Re-checks on every resume.
/// The developer is never locked. Data is not touched.
class LicenseGate extends ConsumerStatefulWidget {
  const LicenseGate({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<LicenseGate> createState() => _LicenseGateState();
}

class _LicenseGateState extends ConsumerState<LicenseGate> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ref.read(licenseServiceProvider).refresh();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authStateProvider).value;
    if (auth == null || auth.status != AuthStatus.signedIn || auth.isDeveloper) return widget.child;
    final svc = ref.watch(licenseServiceProvider);
    final lic = ref.watch(licenseStateProvider).value ?? svc.current;
    final chk = lic.check(ref.watch(clockProvider).now());
    if (chk.locked) {
      return LicenseLockedView(
        check: chk,
        info: lic.info ?? LicenseInfo.permanent,
        checking: lic.checking,
        onRetry: svc.refresh,
        onSignOut: () => ref.read(authServiceProvider).signOut(),
      );
    }
    if (chk.verdict == LicenseVerdict.expiringSoon && auth.role == Role.owner) {
      final c = context.shop;
      return Column(
        children: [
          Material(
            key: const ValueKey('licenseBanner'),
            color: c.value,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(
                  children: [
                    Icon(Icons.schedule, size: 18, color: c.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(expiryBannerAr(chk, lic.info ?? LicenseInfo.permanent), style: TextStyle(color: c.bg, fontSize: 13, height: 1.4)),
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
    return widget.child;
  }
}

/// Full-screen «الترخيص موقوف — تواصل مع المطوّر».
class LicenseLockedView extends StatelessWidget {
  const LicenseLockedView({super.key, required this.check, required this.info, required this.onRetry, required this.onSignOut, this.checking = false});
  final LicenseCheck check;
  final LicenseInfo info;
  final bool checking;
  final VoidCallback onRetry;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final needsCheck = check.verdict == LicenseVerdict.needsCheck;
    final title = needsCheck ? 'لازم نتأكد من الترخيص' : licenseStoppedAr;
    final sub = switch (check.verdict) {
      LicenseVerdict.expired => 'انتهى الترخيص${info.until == null ? '' : ' بتاريخ ${licenseDateAr(info.until!)}'}.',
      LicenseVerdict.needsCheck => 'التطبيق ما اتصل بالسيرفر من أكتر من ${licenseOfflineGrace.inDays} أيام. اتصل بالإنترنت وجرّب مرة تانية.',
      _ => 'الترخيص متوقف حالياً.',
    };
    return Scaffold(
      key: const ValueKey('licenseLocked'),
      backgroundColor: c.bg,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(needsCheck ? Icons.wifi_off_rounded : Icons.lock_outline_rounded, size: 52, color: c.primaryPress),
                  const SizedBox(height: 16),
                  Text(title, textAlign: TextAlign.center, style: TextStyle(fontFamily: AppFonts.heading, fontSize: 22, fontWeight: FontWeight.w700, color: c.value)),
                  const SizedBox(height: 10),
                  Text('$sub\nبيانات المحل محفوظة وما انمسح منها شي.', textAlign: TextAlign.center, style: TextStyle(color: c.label, fontSize: 14, height: 1.7)),
                  const SizedBox(height: 22),
                  PillButton(checking ? 'عم نتحقق…' : 'إعادة المحاولة', block: true, onPressed: checking ? null : onRetry),
                  const SizedBox(height: 10),
                  PillButton('تسجيل الخروج', kind: BtnKind.ghost, block: true, onPressed: onSignOut),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
