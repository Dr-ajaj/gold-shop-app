import 'package:flutter/services.dart' show FilteringTextInputFormatter, LengthLimitingTextInputFormatter;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/app/remember_me.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/config/env.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/widgets.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/showcase.dart';
import 'package:gold_shop_app/features/auth/device_help_box.dart';
import 'package:gold_shop_app/features/install/install_button.dart' show InstallPill;

/// Login gate (prototype `#login`): shimmering logo, Google button, e-mail
/// form, muted Apple note. Nothing else of the app is reachable before this.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  bool _emailMode = false;
  bool _signUp = false;
  String? _info;
  bool _busy = false;
  String? _error;
  final _email = TextEditingController();
  final _pass = TextEditingController();
  final _code = TextEditingController();
  final _passFocus = FocusNode();

  @override
  void dispose() {
    _email.dispose();
    _pass.dispose();
    _code.dispose();
    _passFocus.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() f) async {
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      await f();
    } on AuthException catch (e) {
      // No shop yet: the «بانتظار الموافقة» screen is the answer, not an error.
      if (mounted && e.kind != AuthErrorKind.pendingApproval) setState(() => _error = e.messageAr);
    } on DataException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
    } catch (e) {
      if (mounted) setState(() => _error = const AuthException(AuthErrorKind.other).messageAr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _submit() {
    final email = _email.text.trim();
    if (!email.contains('@')) {
      setState(() => _error = tr('اكتب الإيميل صح'));
      return;
    }
    if (_pass.text.isEmpty) {
      setState(() => _error = tr('اكتب كلمة السر'));
      _passFocus.requestFocus();
      return;
    }
    if (_signUp) {
      if (_pass.text.length < 6) {
        setState(() => _error = tr('كلمة السر 6 أحرف على الأقل'));
        return;
      }
      _run(() async {
        final needsConfirm = await ref.read(authServiceProvider).signUpWithEmail(email, _pass.text);
        if (needsConfirm && mounted) {
          setState(() {
            _info = tr('تأكد من إيميلك — أرسلنا لك رابط التأكيد، وبعدها ارجع سجّل دخولك');
            _signUp = false;
          });
        }
      });
      return;
    }
    // «حساب العرض»: sample shop on the device, the server is never asked.
    if (!ref.read(dataBackendProvider).demo && Showcase.matches(email, _pass.text)) {
      Showcase.start();
      return;
    }
    _run(() => ref.read(authServiceProvider).signInWithEmail(email, _pass.text));
  }

  void _forgot() {
    final email = _email.text.trim();
    if (!email.contains('@')) {
      setState(() => _error = tr('اكتب إيميلك أول'));
      return;
    }
    _run(() async {
      await ref.read(authServiceProvider).resetPassword(email);
      if (mounted) setState(() => _info = tr('تأكد من إيميلك — أرسلنا لك رابط تغيير كلمة السر'));
    });
  }

  /// Second sign-in code (six digits from the authenticator app).
  void _sendCode() {
    final code = _code.text.trim();
    if (code.length != 6) {
      setState(() => _error = tr('الرمز 6 أرقام'));
      return;
    }
    _run(() async {
      try {
        await ref.read(authServiceProvider).verifyCode(code);
      } finally {
        _code.clear();
      }
    });
  }

  /// «بانتظار الموافقة»: send an owner's invite code.
  void _redeem() {
    final code = _code.text.trim().toUpperCase();
    if (code.length < 6) {
      setState(() => _error = tr('اكتب رمز الدعوة (6 أحرف)'));
      return;
    }
    _run(() async {
      final name = await ref.read(invitesRepoProvider).redeem(code);
      if (!mounted) return;
      _code.clear();
      setState(() => _info = tr('أُرسل طلبك إلى صاحب محل {0} ✓', [name]));
    });
  }

  void _leavePending() {
    setState(() {
      _error = null;
      _info = null;
      _emailMode = false;
      _signUp = false;
    });
    ref.read(authServiceProvider).signOut();
  }

  /// Title and text of the «بانتظار الموافقة» screen.
  static (String, String) pendingTexts(AuthState? a) {
    final shop = a?.joinShop;
    if (a?.joinRejected ?? false) {
      return (tr('لم يُقبل طلبك'), tr('صاحب محل {0} ما وافق على الطلب. إذا عندك رمز دعوة جديد اكتبه تحت.', [shop ?? '']));
    }
    if (shop != null) return (pendingApprovalAr, tr('وصل طلبك إلى صاحب محل {0} — يمكنك الدخول فور موافقته.', [shop]));
    if (a?.rejected ?? false) return (tr('لم يُقبل طلبك'), tr('إذا صاحب المحل عطاك رمز دعوة اكتبه تحت.'));
    return (pendingApprovalAr, tr('أُنشئ حسابك ✓ وهو بانتظار الموافقة. إذا أعطاك صاحب المحل رمز دعوة فاكتبه أدناه.'));
  }

  @override
  Widget build(BuildContext context) {
    final shop = ref.watch(shopConfigProvider);
    final auth = ref.watch(authStateProvider).value;
    final demo = ref.watch(dataBackendProvider).demo && Env.demo;
    final c = context.shop;
    final notMember = auth?.status == AuthStatus.notMember;
    final blocked = auth?.status == AuthStatus.blocked;
    final expired = auth?.status == AuthStatus.expired;
    final needsCode = auth?.status == AuthStatus.needsCode;
    final h2 = TextStyle(fontFamily: AppFonts.heading, fontSize: 22, fontWeight: FontWeight.w700, color: c.value);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(child: GoldLogo(width: (MediaQuery.sizeOf(context).width * .62).clamp(0, 230).toDouble())),
                  const SizedBox(height: 4),
                  Text(tr(shop.taglineAr), textAlign: TextAlign.center, style: TextStyle(color: c.label, fontSize: 14)),
                  const SizedBox(height: 28),
                  if (blocked || expired) ...[
                    Text(blocked ? blockedTexts(auth).$1 : accessExpiredAr, key: ValueKey(blocked ? 'blockedTitle' : 'expiredTitle'), textAlign: TextAlign.center, style: h2),
                    if (blocked && blockedTexts(auth).$2 != null) ...[
                      const SizedBox(height: 10),
                      Text(blockedTexts(auth).$2!, key: const ValueKey('blockedText'), textAlign: TextAlign.center, style: TextStyle(color: c.label, fontSize: 14, height: 1.6)),
                    ],
                    if ((auth?.reason ?? '').isNotEmpty || auth?.email != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        [if ((auth?.reason ?? '').isNotEmpty) tr('السبب: {0}', [auth!.reason]), if (auth?.email != null) '(${auth!.email})'].join('\n'),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: c.danger, fontSize: 14, height: 1.6),
                      ),
                    ],
                    const SizedBox(height: 16),
                    if (blocked && auth?.deviceState == 'pending' && ref.watch(deviceHelpProvider) != null) ...[
                      const DeviceHelpBox(),
                      const SizedBox(height: 10),
                    ],
                    if (blocked && (auth?.deviceState ?? 'ok') != 'ok') ...[
                      PillButton(
                        key: const ValueKey('blockedRecheck'),
                        label: tr('تحديث'),
                        expand: true,
                        busy: _busy,
                        onPressed: _busy ? null : () => _run(() => ref.read(authServiceProvider).recheck()),
                      ),
                      const SizedBox(height: 10),
                    ],
                    PillButton(
                      label: tr('رجوع'),
                      kind: PillKind.ghost,
                      expand: true,
                      onPressed: () => ref.read(authServiceProvider).signOut(),
                    ),
                  ] else if (needsCode) ...[
                    Text(tr('رمز التحقق'), key: const ValueKey('codeTitle'), textAlign: TextAlign.center, style: h2),
                    const SizedBox(height: 18),
                    TextField(
                      key: const ValueKey('secondCode'),
                      controller: _code,
                      autofocus: true,
                      keyboardType: TextInputType.number,
                      autofillHints: const [AutofillHints.oneTimeCode],
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.center,
                      onSubmitted: (_) => _sendCode(),
                      decoration: const InputDecoration(hintText: '000000', hintTextDirection: TextDirection.ltr),
                    ),
                    if (_error != null) _err(c),
                    const SizedBox(height: 14),
                    PillButton(label: tr('تأكيد'), expand: true, busy: _busy, onPressed: _busy ? null : _sendCode),
                    const SizedBox(height: 10),
                    PillButton(label: tr('تسجيل الخروج'), kind: PillKind.ghost, expand: true, onPressed: _busy ? null : _leavePending),
                  ] else if (notMember) ...[
                    Text(pendingTexts(auth).$1, key: const ValueKey('pendingTitle'), textAlign: TextAlign.center, style: h2),
                    const SizedBox(height: 10),
                    Text(pendingTexts(auth).$2, key: const ValueKey('pendingText'), textAlign: TextAlign.center, style: TextStyle(color: c.label, fontSize: 14, height: 1.6)),
                    if (auth?.email != null) ...[
                      const SizedBox(height: 6),
                      Text(auth!.email!, textAlign: TextAlign.center, textDirection: TextDirection.ltr, style: TextStyle(color: c.label, fontSize: 13)),
                    ],
                    const SizedBox(height: 18),
                    _field(tr('رمز الدعوة'), TextField(
                      key: const ValueKey('joinCode'),
                      controller: _code,
                      textCapitalization: TextCapitalization.characters,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.center,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _redeem(),
                      decoration: const InputDecoration(hintText: 'ABC234', hintTextDirection: TextDirection.ltr),
                    ), c),
                    if (_error != null) _err(c),
                    if (_info != null) _infoText(c),
                    const SizedBox(height: 12),
                    PillButton(label: tr('إرسال الرمز'), expand: true, busy: _busy, onPressed: _redeem),
                    const SizedBox(height: 10),
                    PillButton(
                      label: tr('تحديث'),
                      kind: PillKind.ghost,
                      expand: true,
                      icon: const Icon(Icons.refresh_rounded),
                      onPressed: _busy ? null : () => _run(() => ref.read(authServiceProvider).recheck()),
                    ),
                    const SizedBox(height: 10),
                    PillButton(label: tr('تسجيل الخروج'), kind: PillKind.ghost, expand: true, onPressed: _busy ? null : _leavePending),
                  ] else if (!_emailMode) ...[
                    Text(tr('تسجيل الدخول'), textAlign: TextAlign.center, style: h2),
                    const SizedBox(height: 14),
                    if (shop.googleEnabled) ...[
                    PillButton(
                      label: tr('الدخول بحساب Google'),
                      kind: PillKind.ghost,
                      size: PillSize.lg,
                      expand: true,
                      busy: _busy,
                      icon: const GoogleMark(),
                      onPressed: () => _run(() => ref.read(authServiceProvider).signInWithGoogle()),
                    ),
                    const SizedBox(height: 10),
                    ],
                    PillButton(
                      label: tr('الدخول بالإيميل'),
                      kind: PillKind.dark,
                      size: PillSize.lg,
                      expand: true,
                      icon: const Icon(Icons.mail_outline_rounded),
                      onPressed: _busy ? null : () => setState(() {
                        _emailMode = true;
                        _error = null;
                      }),
                    ),
                    if (_error != null) _err(c),
                    if (_info != null) _infoText(c),
                    if (!shop.saudiBase) ...[
                    const SizedBox(height: 14),
                    Opacity(
                      opacity: .85,
                      child: Text(tr('الدخول بحساب Apple متاح بالنسخة المدفوعة'), textAlign: TextAlign.center, style: TextStyle(color: c.label, fontSize: 12)),
                    ),
                    ],
                    // A browser tab of the Saudi base: put the app on the device.
                    if (shop.saudiBase) const InstallPill(),
                  ] else ...[
                    Text(_signUp ? tr('إنشاء حساب') : tr('الدخول بالإيميل'), textAlign: TextAlign.center, style: h2),
                    const SizedBox(height: 14),
                    _field(tr('الإيميل'), TextField(
                      controller: _email,
                      autofocus: true,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.username, AutofillHints.email],
                      textDirection: TextDirection.ltr,
                      textInputAction: TextInputAction.next,
                      onSubmitted: (_) => _passFocus.requestFocus(),
                      decoration: const InputDecoration(hintText: 'name@example.com', hintTextDirection: TextDirection.ltr),
                    ), c),
                    const SizedBox(height: 12),
                    _field(tr('كلمة السر'), PasswordField(
                      controller: _pass,
                      focusNode: _passFocus,
                      autofillHints: const [AutofillHints.password],
                      textInputAction: TextInputAction.go,
                      onSubmitted: (_) => _submit(),
                      toggleKey: const ValueKey('loginPassEye'),
                    ), c),
                    if (shop.saudiBase && !_signUp) ...[
                      const SizedBox(height: 6),
                      ValueListenableBuilder<bool>(
                        valueListenable: RememberMe.on,
                        builder: (context, on, _) => InkWell(
                          key: const ValueKey('loginRemember'),
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => RememberMe.set(!on),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(children: [
                              SizedBox(width: 28, height: 28, child: Checkbox(value: on, onChanged: (v) => RememberMe.set(v ?? true), activeColor: c.primary, checkColor: c.onPrimary)),
                              const SizedBox(width: 6),
                              Text(tr('تذكّرني'), style: TextStyle(color: c.value, fontSize: 14)),
                            ]),
                          ),
                        ),
                      ),
                    ],
                    if (_error != null) _err(c),
                    if (_info != null) _infoText(c),
                    const SizedBox(height: 14),
                    PillButton(label: _signUp ? tr('إنشاء حساب') : tr('دخول'), expand: true, busy: _busy, onPressed: _submit),
                    const SizedBox(height: 10),
                    PillButton(
                      label: _signUp ? tr('عندي حساب') : tr('إنشاء حساب'),
                      kind: PillKind.ghost,
                      expand: true,
                      onPressed: _busy ? null : () => setState(() {
                        _signUp = !_signUp;
                        _error = null;
                        _info = null;
                      }),
                    ),
                    if (!_signUp) ...[
                      const SizedBox(height: 4),
                      TextButton(onPressed: _busy ? null : _forgot, child: Text(tr('نسيت كلمة السر'), style: TextStyle(color: c.label, fontSize: 13))),
                    ],
                    const SizedBox(height: 6),
                    PillButton(
                      label: tr('رجوع'),
                      kind: PillKind.ghost,
                      expand: true,
                      onPressed: _busy ? null : () => setState(() {
                        _emailMode = false;
                        _signUp = false;
                        _error = null;
                        _info = null;
                      }),
                    ),
                    if (demo) ...[
                      const SizedBox(height: 14),
                      Text(
                        HomeShop.saudi
                            ? tr('حسابات التجربة:\n{0} (المدير)\n{1} (تسجيل مبيعات فقط)\n{2} (مشاهدة التقارير)\nأي كلمة سر', [neutralSample.owner, neutralSample.sales, neutralSample.viewer])
                            : tr('حسابات التجربة:\nabdulrahman@dardahab.com (المدير)\nsamer@dardahab.com (تسجيل مبيعات فقط)\nlayla@dardahab.com (مشاهدة التقارير)\nأي كلمة سر'),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: c.label, fontSize: 12, height: 1.8),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _err(ShopColors c) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Semantics(
      liveRegion: true,
      child: Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: c.danger, fontSize: 13, height: 1.5)),
    ),
  );

  Widget _infoText(ShopColors c) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Semantics(
      liveRegion: true,
      child: Text(_info!, textAlign: TextAlign.center, style: TextStyle(color: c.ok, fontSize: 13, height: 1.5)),
    ),
  );

  Widget _field(String label, Widget input, ShopColors c) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsetsDirectional.only(start: 4, bottom: 4),
        child: Text(label, style: TextStyle(fontSize: 13, color: c.label)),
      ),
      input,
    ],
  );
}

/// The four-colour Google "G" (drawn, no asset needed).
class GoogleMark extends StatelessWidget {
  const GoogleMark({super.key, this.size = 20});
  final double size;
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: const _GPainter());
}

class _GPainter extends CustomPainter {
  const _GPainter();
  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, st = w * .2;
    final r = Rect.fromLTWH(st / 2, st / 2, w - st, w - st);
    Paint p(int c) => Paint()
      ..color = Color(c)
      ..style = PaintingStyle.stroke
      ..strokeWidth = st;
    const d = 3.14159265 / 180;
    canvas.drawArc(r, -40 * d, -95 * d, false, p(0xFFEA4335)); // red, top
    canvas.drawArc(r, -135 * d, -90 * d, false, p(0xFFFBBC05)); // yellow, left
    canvas.drawArc(r, -225 * d, -90 * d, false, p(0xFF34A853)); // green, bottom
    canvas.drawArc(r, -315 * d, -45 * d, false, p(0xFF4285F4)); // blue, right
    canvas.drawRect(Rect.fromLTWH(w * .5, w * .5 - st / 2, w * .5 - st / 4, st), Paint()..color = const Color(0xFF4285F4));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
