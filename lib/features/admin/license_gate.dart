import 'dart:async';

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
    0 => Terms.english ? 'today' : tr('اليوم'),
    1 => tr('بكرا'),
    2 => tr('بعد يومين'),
    _ => tr('بعد {0}', [d <= 10 ? tr('{0} أيام', [d]) : tr('{0} يوم', [d])]),
  };
  final date = info.until == null ? '' : ' (${licenseDateAr(info.until!)})';
  return tr('ينتهي الترخيص {0}{1} — تواصل مع المطوّر للتجديد', [when, date]);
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
  /// Developer message the owner closed (shown again only when it changes).
  String? _dismissedMsg;

  /// The member chose «افتح للقراءة فقط» on the offline screen.
  bool _readOnly = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  /// The message goes at its end while the screen is open, offline too.
  Timer? _endTimer;
  DateTime? _end;
  void _endMessageAt(DateTime? end, DateTime now) {
    if (end == _end) return;
    _end = end;
    _endTimer?.cancel();
    final left = end?.difference(now);
    // A browser's timer holds about 24 days; a later end is met on a rebuild.
    if (left == null || left.isNegative || left.inDays > 20) return;
    _endTimer = Timer(left + const Duration(seconds: 1), () {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _endTimer?.cancel();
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
    ref.watch(todayProvider); // re-check expiry when the day changes
    ref.watch(writeLockReasonProvider); // re-check when the grace changes
    final chk = lic.check(ref.watch(clockProvider).now(), graceUntil: ref.watch(writeLockProvider)?.activeGraceUntil);
    // Only the «no internet» lock has a read-only way in; a suspended, paused
    // or expired license stays fully locked.
    final offline = chk.verdict == LicenseVerdict.needsCheck;
    final viewOnly = offline && _readOnly;
    final lock = ref.watch(writeLockProvider);
    if (lock != null && lock.viewOnly != viewOnly) {
      WidgetsBinding.instance.addPostFrameCallback((_) => lock.setViewOnly(viewOnly));
    }
    if (!offline) _readOnly = false;
    if (chk.locked && !viewOnly) {
      return LicenseLockedView(
        onReadOnly: offline
            ? () {
                lock?.setViewOnly(true);
                setState(() => _readOnly = true);
              }
            : null,
        check: chk,
        info: lic.info ?? LicenseInfo.permanent,
        checking: lic.checking,
        onRetry: svc.refresh,
        onSignOut: () => ref.read(authServiceProvider).signOut(),
      );
    }
    final info = lic.info ?? LicenseInfo.permanent;
    final msg = info.ownerMessage.trim();
    final end = info.ownerMessageUntil, now = ref.watch(clockProvider).now();
    _endMessageAt(end, now);
    final showMsg = auth.role == Role.owner && msg.isNotEmpty && msg != _dismissedMsg && (end == null || end.isAfter(now));
    final showExpiry = chk.verdict == LicenseVerdict.expiringSoon && auth.role == Role.owner;
    if (showExpiry || showMsg) {
      final c = context.shop;
      return Column(
        children: [
          if (showMsg)
            Material(
              key: const ValueKey('ownerMessageBanner'),
              color: c.card,
              child: SafeArea(
                bottom: false,
                child: Container(
                  decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line, width: .5))),
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 4, 6),
                  child: Row(
                    children: [
                      Icon(Icons.mail_outline_rounded, size: 18, color: c.primaryPress),
                      const SizedBox(width: 8),
                      Expanded(child: Text(msg, style: TextStyle(color: c.value, fontSize: 13, height: 1.4))),
                      // No Tooltip/IconButton here: this sits above the Navigator's Overlay.
                      Semantics(
                        button: true,
                        label: tr('إغلاق'),
                        excludeSemantics: true,
                        child: InkResponse(
                          key: const ValueKey('ownerMessageClose'),
                          onTap: () => setState(() => _dismissedMsg = msg),
                          child: Padding(padding: const EdgeInsets.all(10), child: Icon(Icons.close_rounded, size: 18, color: c.label)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (showExpiry)
          Material(
            key: const ValueKey('licenseBanner'),
            color: c.value,
            child: SafeArea(
              bottom: false,
              top: !showMsg,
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
  const LicenseLockedView({super.key, required this.check, required this.info, required this.onRetry, required this.onSignOut, this.onReadOnly, this.checking = false});
  final LicenseCheck check;
  final LicenseInfo info;
  final bool checking;
  final VoidCallback onRetry;
  final VoidCallback onSignOut;

  /// Offline lock only: open the app without saving anything.
  final VoidCallback? onReadOnly;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final needsCheck = check.verdict == LicenseVerdict.needsCheck;
    final paused = check.verdict == LicenseVerdict.paused;
    final title = needsCheck ? tr('يجب التحقق من الترخيص') : (paused ? tr('التطبيق متوقف مؤقتاً') : licenseStoppedAr);
    final sub = switch (check.verdict) {
      LicenseVerdict.expired => tr('انتهى الترخيص{0}.', [info.until == null ? '' : tr(' بتاريخ {0}', [licenseDateAr(info.until!)])]),
      LicenseVerdict.paused => tr('نعتذر عن الإزعاج، أوقف المطوّر التطبيق مؤقتاً وسيعود قريباً.'),
      LicenseVerdict.needsCheck => tr('لم يتصل التطبيق بالخادم منذ أكثر من {0} أيام. اتصل بالإنترنت وحاول مرة أخرى.', [licenseOfflineGrace.inDays]),
      _ => tr('الترخيص متوقف حالياً.'),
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
                  Icon(needsCheck ? Icons.wifi_off_rounded : (paused ? Icons.pause_circle_outline_rounded : Icons.lock_outline_rounded), size: 52, color: c.primaryPress),
                  const SizedBox(height: 16),
                  Text(title, textAlign: TextAlign.center, style: TextStyle(fontFamily: AppFonts.heading, fontSize: 22, fontWeight: FontWeight.w700, color: c.value)),
                  const SizedBox(height: 10),
                  Text(tr('{0}\nبيانات المحل محفوظة ولم يُمسح منها شيء.', [sub]), textAlign: TextAlign.center, style: TextStyle(color: c.label, fontSize: 14, height: 1.7)),
                  const SizedBox(height: 22),
                  PillButton(checking ? tr('جارٍ التحقق…') : tr('إعادة المحاولة'), block: true, onPressed: checking ? null : onRetry),
                  if (onReadOnly != null) ...[
                    const SizedBox(height: 10),
                    PillButton(tx('افتح للقراءة فقط', 'فتح للقراءة فقط'), key: const ValueKey('licenseReadOnly'), kind: BtnKind.ghost, block: true, onPressed: onReadOnly),
                  ],
                  const SizedBox(height: 10),
                  PillButton(tr('تسجيل الخروج'), kind: BtnKind.ghost, block: true, onPressed: onSignOut),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
