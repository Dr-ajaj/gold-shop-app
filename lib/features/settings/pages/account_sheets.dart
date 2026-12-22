import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/widgets/password_field.dart';
import 'package:gold_shop_app/data/data.dart';

import '../widgets/kit.dart';

/// Account rows (تغيير كلمة السر / تغيير الإيميل) for any signed-in user.
class AccountCard extends StatelessWidget {
  const AccountCard({super.key, this.email});
  final String? email;

  @override
  Widget build(BuildContext context) => ListCard(
    key: const ValueKey('accountCard'),
    children: [
      ListRow(
        key: const ValueKey('accPassword'),
        leading: const IconBox(Icons.lock_reset_rounded, soft: true),
        title: tx('تغيير كلمة السر', 'تغيير كلمة المرور'),
        onTap: () => showChangePasswordSheet(context),
      ),
      ListRow(
        key: const ValueKey('accEmail'),
        leading: const IconBox(Icons.alternate_email_rounded, soft: true),
        title: tx('تغيير الإيميل', 'تغيير البريد الإلكتروني'),
        subtitle: email,
        subtitleLtr: true,
        onTap: () => showChangeEmailSheet(context),
      ),
    ],
  );
}

/// Small menu opened from the user name (top bar).
Future<void> showAccountMenu(BuildContext context, {String? email}) => showShopSheet<void>(
  context,
  (ctx) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SheetTitle('الحساب'),
      AccountCard(email: email),
    ],
  ),
  closeButton: false,
);

Future<void> showChangePasswordSheet(BuildContext context) => showShopSheet<void>(context, (_) => const _PasswordForm());

Future<void> showChangeEmailSheet(BuildContext context) => showShopSheet<void>(context, (_) => const _EmailForm());

String _authErr(Object e) => e is AuthException ? (e.detail.isNotEmpty && e.kind == AuthErrorKind.other ? e.detail : e.messageAr) : tx('صار خطأ، جرّب مرة تانية', 'حدث خطأ، حاول مرة أخرى');

class _PasswordForm extends ConsumerStatefulWidget {
  const _PasswordForm();
  @override
  ConsumerState<_PasswordForm> createState() => _PasswordFormState();
}

class _PasswordFormState extends ConsumerState<_PasswordForm> {
  final _p1 = TextEditingController();
  final _p2 = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _p1.dispose();
    _p2.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final p = _p1.text;
    if (p.length < 6) return setState(() => _error = tx('كلمة السر لازم تكون 6 أحرف على الأقل', 'يجب ألا تقل كلمة المرور عن 6 أحرف'));
    if (p != _p2.text) return setState(() => _error = tx('التأكيد ما بيطابق كلمة السر', 'التأكيد لا يطابق كلمة المرور'));
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authServiceProvider).changePassword(p);
      if (!mounted) return;
      Navigator.of(context).pop();
      showToast(context, tx('تغيّرت كلمة السر ✓', 'تم تغيير كلمة المرور ✓'));
    } catch (e) {
      if (mounted) setState(() => _error = _authErr(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SheetTitle(tx('تغيير كلمة السر', 'تغيير كلمة المرور')),
      _Secret(label: tx('كلمة السر الجديدة', 'كلمة المرور الجديدة'), controller: _p1, fieldKey: const ValueKey('accP1')),
      _Secret(label: tx('تأكيد كلمة السر', 'تأكيد كلمة المرور'), controller: _p2, fieldKey: const ValueKey('accP2')),
      ErrorLine(_error),
      PillButton(_busy ? tx('عم نحفظ…', 'جارٍ الحفظ…') : 'حفظ', key: const ValueKey('accPSave'), block: true, onPressed: _busy ? null : _save),
    ],
  );
}

class _EmailForm extends ConsumerStatefulWidget {
  const _EmailForm();
  @override
  ConsumerState<_EmailForm> createState() => _EmailFormState();
}

class _EmailFormState extends ConsumerState<_EmailForm> {
  final _e = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _e.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final e = _e.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e)) return setState(() => _error = tx('اكتب إيميل صحيح', 'أدخل بريداً إلكترونياً صحيحاً'));
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authServiceProvider).changeEmail(e);
      if (!mounted) return;
      Navigator.of(context).pop();
      showToast(context, tx('بعتنا رسالة تأكيد على الإيميل الجديد', 'أرسلنا رسالة تأكيد إلى البريد الإلكتروني الجديد'));
    } catch (x) {
      if (mounted) setState(() => _error = _authErr(x));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SheetTitle(tx('تغيير الإيميل', 'تغيير البريد الإلكتروني')),
      LabeledField(label: tx('الإيميل الجديد', 'البريد الإلكتروني الجديد'), controller: _e, keyboardType: TextInputType.emailAddress, numeric: true, fieldKey: const ValueKey('accEmailField')),
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(
          tx('رح توصلك رسالة تأكيد على الإيميل الجديد. التغيير بيصير فعلياً بس تضغط على الرابط يلي فيها، ولحد وقتها بتضل تدخل بالإيميل القديم.', 'ستصلك رسالة تأكيد على البريد الإلكتروني الجديد. يتم التغيير فعلياً بعد الضغط على الرابط الموجود فيها، وحتى ذلك الحين يستمر الدخول بالبريد الحالي.'),
          style: TextStyle(fontSize: 12, height: 1.6, color: Theme.of(context).hintColor),
        ),
      ),
      ErrorLine(_error),
      PillButton(_busy ? tx('عم نبعت…', 'جارٍ الإرسال…') : 'إرسال رسالة التأكيد', key: const ValueKey('accESave'), block: true, onPressed: _busy ? null : _save),
    ],
  );
}

/// Password field (hidden; eye button shows it).
class _Secret extends StatelessWidget {
  const _Secret({required this.label, required this.controller, this.fieldKey});
  final String label;
  final TextEditingController controller;
  final Key? fieldKey;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: PasswordField(
      fieldKey: fieldKey,
      controller: controller,
      decoration: InputDecoration(labelText: label, floatingLabelBehavior: FloatingLabelBehavior.always),
    ),
  );
}
