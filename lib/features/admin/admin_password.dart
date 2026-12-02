import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/password_field.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/settings/widgets/kit.dart';

/// Developer only («لوحة المطوّر»): sets a new password for an account that
/// forgot its own (or can't get the reset e-mail). The old password is never
/// shown — the server only has its hash. [confirmed] false / null (unknown)
/// shows «تأكيد الإيميل كمان» (off by default); true hides it.
/// Returns true when the password changed.
Future<bool> showAdminSetPasswordDialog(BuildContext context, {required String userId, required String email, bool? confirmed}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (_) => _SetPasswordDialog(userId: userId, email: email, showConfirm: confirmed != true),
  );
  return r ?? false;
}

/// «⋮» on an account row of the developer panel with «تغيير كلمة السر».
class AdminAccountMenu extends StatelessWidget {
  const AdminAccountMenu({super.key, required this.userId, required this.email, this.confirmed, this.onChanged});
  final String userId;
  final String email;
  final bool? confirmed;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return PopupMenuButton<String>(
      key: ValueKey('acctMenu_$userId'),
      tooltip: 'خيارات الحساب',
      icon: Icon(Icons.more_vert, size: 20, color: c.label),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 170),
      color: c.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      onSelected: (_) async {
        if (await showAdminSetPasswordDialog(context, userId: userId, email: email, confirmed: confirmed)) onChanged?.call();
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          key: ValueKey('acctPw_$userId'),
          value: 'password',
          child: Row(
            children: [
              Icon(Icons.key_outlined, size: 18, color: c.primaryPress),
              const SizedBox(width: 10),
              const Text('تغيير كلمة السر'),
            ],
          ),
        ),
      ],
    );
  }
}

class _SetPasswordDialog extends ConsumerStatefulWidget {
  const _SetPasswordDialog({required this.userId, required this.email, required this.showConfirm});
  final String userId;
  final String email;
  final bool showConfirm;
  @override
  ConsumerState<_SetPasswordDialog> createState() => _SetPasswordDialogState();
}

class _SetPasswordDialogState extends ConsumerState<_SetPasswordDialog> {
  final _p1 = TextEditingController();
  final _p2 = TextEditingController();
  bool _confirm = false;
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
    if (p.length < adminMinPasswordLength) return setState(() => _error = weakPasswordError.messageAr);
    if (p != _p2.text) return setState(() => _error = 'التأكيد ما بيطابق كلمة السر');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(adminRepoProvider).setPassword(userId: widget.userId, password: p, confirmEmail: widget.showConfirm && _confirm);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop(true);
      messenger?.hideCurrentSnackBar();
      messenger?.showSnackBar(
        const SnackBar(
          content: Text('تغيّرت كلمة السر ✓', textAlign: TextAlign.center),
          duration: Duration(milliseconds: 1800),
        ),
      );
    } on DataException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
    } catch (_) {
      if (mounted) setState(() => _error = 'صار خطأ، جرّب مرة تانية');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(String label, TextEditingController ctl, Key key) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: PasswordField(
      fieldKey: key,
      controller: ctl,
      decoration: InputDecoration(labelText: label, floatingLabelBehavior: FloatingLabelBehavior.always),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return AlertDialog(
      key: const ValueKey('pwDialog'),
      backgroundColor: c.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: const Text('تغيير كلمة السر', style: TextStyle(fontFamily: AppFonts.heading, fontSize: 18)),
      content: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 300, maxWidth: 380),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.email,
                textDirection: TextDirection.ltr,
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 14),
                child: Text(
                  'كلمة السر القديمة ما بتنعرض لحدا — بتحط وحدة جديدة وبتبعتلو ياها، وبيطلع من الأجهزة التانية.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: c.label, height: 1.6),
                ),
              ),
              _field('كلمة السر الجديدة', _p1, const ValueKey('pwNew')),
              _field('تأكيد كلمة السر', _p2, const ValueKey('pwRepeat')),
              if (widget.showConfirm)
                InkWell(
                  key: const ValueKey('pwConfirmEmail'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: _busy ? null : () => setState(() => _confirm = !_confirm),
                  child: Row(
                    children: [
                      Checkbox(value: _confirm, onChanged: _busy ? null : (v) => setState(() => _confirm = v ?? false), activeColor: c.primary),
                      const Text('تأكيد الإيميل كمان'),
                    ],
                  ),
                ),
              ErrorLine(_error),
            ],
          ),
        ),
      ),
      actionsAlignment: MainAxisAlignment.center,
      actions: [
        Row(
          children: [
            Expanded(
              child: PillButton('إلغاء', kind: BtnKind.ghost, size: BtnSize.sm, onPressed: _busy ? null : () => Navigator.pop(context, false)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: PillButton(_busy ? 'عم نحفظ…' : 'تغيير', key: const ValueKey('pwSave'), size: BtnSize.sm, onPressed: _busy ? null : _save),
            ),
          ],
        ),
      ],
    );
  }
}
