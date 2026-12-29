/// «دخول الدعم بموافقة المحل» (v199), on the screen. No new button anywhere:
///
/// * the developer's app asks the shop by itself when he signs in, and shows
///   only «بانتظار موافقة المحل» (or the answer) until the yes;
/// * the owner and any manager get «الدعم الفني يطلب الدخول لإجراء تعديل»
///   with «موافق» / «رفض»;
/// * while he works, the shop's people see «التطبيق متوقف مؤقتاً», and the app
///   goes on by itself when he signs out, closes the app or leaves it idle.
///
/// The server enforces all of it; this only follows `support_state()`.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/settings/widgets/kit.dart';

/// How often the shop's people ask (a request should not wait long).
const supportPollEvery = Duration(seconds: 10);

/// How often the developer's app asks while it waits for the answer.
const supportWaitPollEvery = Duration(seconds: 5);

/// The developer's heartbeat while he works (the server ends a visit after 5
/// minutes without one, or 60 minutes without use).
const supportBeatEvery = Duration(minutes: 1);

class SupportGate extends ConsumerStatefulWidget {
  const SupportGate({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<SupportGate> createState() => _SupportGateState();
}

class _SupportGateState extends ConsumerState<SupportGate> with WidgetsBindingObserver {
  SupportConsentState _s = SupportConsentState.off;
  Timer? _timer;
  String? _who; // the account the timers run for
  bool _dev = false;
  bool _asked = false; // the developer's app asked once since sign-in
  bool _busy = false;
  DateTime _used = DateTime.now();
  DateTime _beat = DateTime.now();

  SupportConsentService? get _svc => ref.read(supportConsentProvider);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_who == null) return;
    if (state == AppLifecycleState.resumed) {
      _schedule(now: true);
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      _timer?.cancel(); // no heartbeat while closed: the server ends the visit
    }
  }

  void _follow(AuthState? auth) {
    final open = auth != null && (auth.status == AuthStatus.signedIn || auth.status == AuthStatus.developer) && auth.user != null;
    final who = open && _svc != null ? '${auth.user!.id} ${auth.isDeveloper}' : null;
    if (who == _who) return;
    _who = who;
    _dev = auth?.isDeveloper ?? false;
    _asked = false;
    _timer?.cancel();
    _s = SupportConsentState.off;
    if (who != null) _schedule(now: true);
  }

  void _schedule({bool now = false}) {
    _timer?.cancel();
    if (_who == null) return;
    final every = !_dev ? supportPollEvery : (_s.on && _s.status == SupportStatus.approved ? supportBeatEvery : supportWaitPollEvery);
    if (now) {
      scheduleMicrotask(_tick);
    } else {
      _timer = Timer(every, _tick);
    }
  }

  Future<void> _tick() async {
    final svc = _svc, who = _who;
    if (svc == null || who == null) return;
    try {
      final SupportConsentState next;
      if (!_dev) {
        next = await svc.state();
      } else if (!_asked) {
        _asked = true;
        next = await svc.request();
      } else if (_s.status == SupportStatus.approved) {
        next = await svc.beat(active: _used.isAfter(_beat));
        _beat = DateTime.now();
      } else {
        next = await svc.state();
      }
      if (!mounted || who != _who) return;
      _apply(next);
    } catch (_) {
      // Offline or a hiccup: keep what is shown, ask again later.
    }
    if (mounted && who == _who) _schedule();
  }

  void _apply(SupportConsentState next) {
    final was = _s;
    setState(() => _s = next);
    // He is in: read the shop now instead of waiting for the next sync.
    if (_dev && next.on && next.status == SupportStatus.approved && was.status != SupportStatus.approved) {
      _used = _beat = DateTime.now();
      unawaited(() async {
        try {
          await ref.read(authServiceProvider).recheck();
          await ref.read(syncServiceProvider).syncNow();
        } catch (_) {}
      }());
    }
  }

  Future<void> _answer(bool ok) async {
    final ask = _s.ask, svc = _svc;
    if (ask == null || svc == null || _busy) return;
    setState(() => _busy = true);
    try {
      _apply(await svc.answer(ask.id, ok: ok));
    } catch (_) {
      // Already answered elsewhere or expired: the next look says so.
      try {
        _apply(await svc.state());
      } catch (_) {}
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _askAgain() async {
    final svc = _svc;
    if (svc == null || _busy) return;
    setState(() => _busy = true);
    try {
      _apply(await svc.request());
    } catch (_) {
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    _schedule();
  }

  void _signOut() => unawaited(ref.read(authServiceProvider).signOut());

  @override
  Widget build(BuildContext context) {
    _follow(ref.watch(authStateProvider).value);
    if (_who == null || !_s.on) return widget.child;
    if (_dev) {
      if (_s.developerLocked) {
        return SupportWaitView(state: _s, busy: _busy, onAskAgain: _askAgain, onSignOut: _signOut);
      }
      return Listener(behavior: HitTestBehavior.translucent, onPointerDown: (_) => _used = DateTime.now(), child: widget.child);
    }
    return Stack(
      children: [
        widget.child,
        if (_s.paused) const Positioned.fill(child: SupportPauseView()),
        if (!_s.paused && _s.ask != null)
          Positioned.fill(child: SupportAskView(busy: _busy, onAnswer: _answer)),
      ],
    );
  }
}

/// Owner / manager: «الدعم الفني يطلب الدخول لإجراء تعديل».
class SupportAskView extends StatelessWidget {
  const SupportAskView({super.key, required this.onAnswer, this.busy = false});
  final void Function(bool ok) onAnswer;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    // Above the Navigator's Overlay: no Tooltip / dialog here.
    return Material(
      key: const ValueKey('supportAsk'),
      color: Colors.black54,
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Container(
                padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
                decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(22), border: Border.all(color: c.line, width: .5)),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(Icons.support_agent_rounded, size: 44, color: c.primaryPress),
                    const SizedBox(height: 14),
                    Text(tr('الدعم الفني يطلب الدخول لإجراء تعديل'), textAlign: TextAlign.center,
                        style: TextStyle(fontFamily: AppFonts.heading, fontSize: 19, fontWeight: FontWeight.w700, color: c.value, height: 1.5)),
                    const SizedBox(height: 8),
                    Text(tr('عند الموافقة يتوقف التطبيق مؤقتاً لحين انتهاء التعديل، ثم يعود وحده.'), textAlign: TextAlign.center,
                        style: TextStyle(color: c.label, fontSize: 13.5, height: 1.7)),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(child: PillButton(tr('موافق'), key: const ValueKey('supportApprove'), block: true, onPressed: busy ? null : () => onAnswer(true))),
                        const SizedBox(width: 10),
                        Expanded(child: PillButton(tr('رفض'), key: const ValueKey('supportReject'), kind: BtnKind.ghost, block: true, onPressed: busy ? null : () => onAnswer(false))),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The shop's people while the developer works: calm, nothing to press.
class SupportPauseView extends StatelessWidget {
  const SupportPauseView({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Material(
      key: const ValueKey('supportPause'),
      color: c.bg,
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.pause_circle_outline_rounded, size: 56, color: c.primaryPress),
                  const SizedBox(height: 18),
                  Text(tr('التطبيق متوقف مؤقتاً'), textAlign: TextAlign.center,
                      style: TextStyle(fontFamily: AppFonts.heading, fontSize: 22, fontWeight: FontWeight.w700, color: c.value)),
                  const SizedBox(height: 10),
                  Text(tr('الدعم الفني يجري تعديلاً، ويعود التطبيق وحده عند الانتهاء.\nبيانات المحل محفوظة.'), textAlign: TextAlign.center,
                      style: TextStyle(color: c.label, fontSize: 14, height: 1.8)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The developer's own app until the shop says yes.
class SupportWaitView extends StatelessWidget {
  const SupportWaitView({super.key, required this.state, required this.onAskAgain, required this.onSignOut, this.busy = false});
  final SupportConsentState state;
  final VoidCallback onAskAgain;
  final VoidCallback onSignOut;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final (icon, title, sub) = switch (state.status) {
      SupportStatus.rejected => (Icons.block_rounded, tr('رفض المحل الدخول'), tr('لا يمكن الوصول إلى بيانات المحل.')),
      SupportStatus.expired => (Icons.schedule_rounded, tr('لم يرد المحل على الطلب'), tr('انتهت مهلة الطلب (15 دقيقة).')),
      SupportStatus.ended => (Icons.check_circle_outline_rounded, tr('انتهت جلسة الدعم'), switch (state.endReason) {
          'idle' => tr('انتهت بعد 60 دقيقة بلا استخدام، وعاد تطبيق المحل للعمل.'),
          _ => tr('عاد تطبيق المحل للعمل.'),
        }),
      _ => (Icons.hourglass_top_rounded, tr('بانتظار موافقة المحل'), tr('أُرسل الطلب إلى صاحب المحل. يفتح المحل هنا عند موافقته.')),
    };
    final waiting = state.status == SupportStatus.pending || state.status == SupportStatus.none;
    return Scaffold(
      key: const ValueKey('supportWait'),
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
                  Icon(icon, size: 52, color: c.primaryPress),
                  const SizedBox(height: 16),
                  Text(title, textAlign: TextAlign.center, style: TextStyle(fontFamily: AppFonts.heading, fontSize: 22, fontWeight: FontWeight.w700, color: c.value)),
                  const SizedBox(height: 10),
                  Text(sub, textAlign: TextAlign.center, style: TextStyle(color: c.label, fontSize: 14, height: 1.7)),
                  if (waiting) ...[
                    const SizedBox(height: 20),
                    Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: c.primaryPress))),
                  ],
                  const SizedBox(height: 22),
                  if (!waiting) ...[
                    PillButton(tr('اطلب الدخول مرة أخرى'), key: const ValueKey('supportAskAgain'), block: true, onPressed: busy ? null : onAskAgain),
                    const SizedBox(height: 10),
                  ],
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
