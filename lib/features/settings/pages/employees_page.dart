import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../data/update_service.dart';
import '../settings_providers.dart';
import '../widgets/kit.dart';
import 'activity_page.dart';

/// Pill that opens a role menu.
class RoleSelect extends StatelessWidget {
  const RoleSelect({super.key, required this.value, required this.onChanged, this.roles = Role.values});
  final Role value;
  final ValueChanged<Role> onChanged;
  final List<Role> roles;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return PopupMenuButton<Role>(
      initialValue: value,
      onSelected: onChanged,
      color: c.card,
      itemBuilder: (_) => [for (final r in roles) PopupMenuItem(value: r, child: Text(r.labelAr))],
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(999), border: Border.all(color: c.line, width: .5)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(value.labelAr, style: TextStyle(fontSize: 13, color: c.value)),
            const SizedBox(width: 4),
            Icon(Icons.expand_more, size: 18, color: c.label),
          ],
        ),
      ),
    );
  }
}

/// الموظفون: list, invite by email with a role, remove, invite QR, activity log.
class EmployeesPage extends ConsumerStatefulWidget {
  const EmployeesPage({super.key});

  @override
  ConsumerState<EmployeesPage> createState() => _EmployeesPageState();
}

class _EmployeesPageState extends ConsumerState<EmployeesPage> {
  final _email = TextEditingController();
  Role _role = Role.sales;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _invite() async {
    final em = _email.text.trim().toLowerCase();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(em)) {
      setState(() => _error = 'الإيميل غير صحيح');
      return;
    }
    try {
      await ref.read(membersRepoProvider).invite(email: em, role: _role);
      if (!mounted) return;
      _email.clear();
      setState(() => _error = null);
      showToast(context, 'انبعتت الدعوة ✓');
    } on DataException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
    }
  }

  Future<void> _setRole(Member m, Role r) async {
    try {
      await ref.read(membersRepoProvider).update(m.copyWith(role: r));
      if (mounted) showToast(context, 'تم ✓');
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    }
  }

  Future<void> _remove(Member u) async {
    final ok = await confirmDialog(context, title: 'إزالة موظف', message: 'إزالة ${u.email}؟ ما عاد يقدر يدخل على المحل.', confirmLabel: 'إزالة', danger: true);
    if (!ok) return;
    try {
      await ref.read(membersRepoProvider).remove(u.id);
      if (mounted) showToast(context, 'تمت الإزالة');
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    }
  }

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(currentRoleProvider);
    final manage = role?.canManageMembers ?? false;
    final c = context.shop;
    final members = [...(ref.watch(membersProvider).value ?? const <Member>[])]
      ..sort((a, b) => a.role.index.compareTo(b.role.index));
    return SubPage(
      title: 'الموظفون',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListCard(
            children: [
              for (final u in members)
                ListRow(
                  key: ValueKey('member_${u.id}'),
                  leading: IconBox(null, soft: true, round: true, text: u.label.isEmpty ? '؟' : String.fromCharCode(u.label.runes.first).toUpperCase()),
                  title: u.role == Role.owner ? '${u.label} · صاحب المحل' : u.label,
                  subtitle: u.pending ? '${u.email} · بانتظار أول دخول' : u.email,
                  subtitleLtr: true,
                  chevron: false,
                  trailing: u.role == Role.owner || !manage
                      ? TagPill(u.role.labelAr)
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            RoleSelect(value: u.role, onChanged: (r) => _setRole(u, r)),
                            IconButton(
                              key: ValueKey('rm_${u.id}'),
                              tooltip: 'إزالة',
                              icon: Icon(Icons.close, color: c.danger),
                              onPressed: () => _remove(u),
                            ),
                          ],
                        ),
                ),
            ],
          ),
          if (manage) ...[
            ShopCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const CardTitle('إضافة موظف'),
                  LabeledField(label: 'إيميل الموظف', controller: _email, numeric: true, keyboardType: TextInputType.emailAddress, hint: 'name@example.com', fieldKey: const ValueKey('emEmail')),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(
                      children: [
                        Text('الصلاحية', style: TextStyle(color: c.label)),
                        const Spacer(),
                        RoleSelect(key: const ValueKey('emRole'), value: _role, onChanged: (r) => setState(() => _role = r)),
                      ],
                    ),
                  ),
                  ErrorLine(_error),
                  PillButton('إرسال دعوة', block: true, onPressed: _invite),
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text('الموظف بيدخل بنفس الإيميل (Google أو إيميل وكلمة سر) وبيشوف بس اللي بتسمحلو فيه.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: c.label)),
                  ),
                ],
              ),
            ),
            PillButton('دعوة موظف (QR)', block: true, onPressed: () => showInviteQr(context, ref)),
            const SizedBox(height: 10),
          ],
          if (role?.canSeeActivity ?? false)
            PillButton('سجل النشاط', kind: BtnKind.ghost, block: true, onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ActivityPage()))),
        ],
      ),
    );
  }
}

/// New one-time join code for the QR invite (6 unambiguous characters).
String newInviteCode([Random? rng]) {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  final r = rng ?? Random.secure();
  return String.fromCharCodes([for (var i = 0; i < 6; i++) chars.codeUnitAt(r.nextInt(chars.length))]);
}

/// Shows the invite QR for `…/<shop>/?join=<code>` with copy / share buttons.
Future<void> showInviteQr(BuildContext context, WidgetRef ref) async {
  final shop = ref.read(shopConfigProvider);
  final code = newInviteCode();
  final url = inviteUrl(shop.shopId, code);
  final msg = 'انضم لمحل ${shop.nameAr} على التطبيق: $url — رمز الدعوة: $code';
  await showShopSheet<void>(context, (ctx) {
    final c = ctx.shop;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SheetTitle('دعوة موظف'),
        Text('خلّي الموظف يصوّر الرمز بكاميرا الموبايل', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: c.label)),
        const SizedBox(height: 10),
        Center(
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.line, width: .5)),
            child: QrImageView(
              key: const ValueKey('inviteQr'),
              data: url,
              size: 200,
              backgroundColor: Colors.white,
              eyeStyle: QrEyeStyle(eyeShape: QrEyeShape.square, color: c.text),
              dataModuleStyle: QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: c.text),
              semanticsLabel: 'QR: $url',
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(code, key: const ValueKey('inviteCode'), textAlign: TextAlign.center, textDirection: TextDirection.ltr, style: numberStyle(c, size: 26).copyWith(letterSpacing: 4)),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(url, textAlign: TextAlign.center, textDirection: TextDirection.ltr, style: TextStyle(fontSize: 12, color: c.label)),
        ),
        PillButton('مشاركة الرابط', kind: BtnKind.wa, block: true, onPressed: () => SharePlus.instance.share(ShareParams(text: msg))),
        const SizedBox(height: 10),
        PillButton(
          'نسخ الرابط',
          kind: BtnKind.ghost,
          block: true,
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: url));
            if (ctx.mounted) showToast(ctx, 'تم النسخ ✓');
          },
        ),
        const SizedBox(height: 10),
        PillButton('إغلاق', kind: BtnKind.ghost, block: true, onPressed: () => Navigator.pop(ctx)),
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text('الرمز لمرة وحدة. بعد ما يفتح الرابط بينزّل التطبيق وبيدخل بإيميلو.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: c.label)),
        ),
      ],
    );
  });
}
