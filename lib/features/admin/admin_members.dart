import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/settings/pages/employees_page.dart' show RoleSelect;
import 'package:gold_shop_app/features/settings/widgets/kit.dart';

import 'admin_password.dart';
import 'admin_providers.dart';
import 'admin_screen.dart' show adminRun;

/// Members of a shop for the developer: who added them and when, last
/// sign-in, block/unblock with a reason, role/active/remove, add; plus
/// sign-ups that never confirmed their e-mail («تأكيد الحساب»).
class AdminMembersSection extends ConsumerWidget {
  const AdminMembersSection({super.key, required this.shop});
  final ShopLicense shop;

  void _refresh(WidgetRef ref) {
    ref.invalidate(adminMembersProvider(shop.shopId));
    ref.invalidate(adminUnconfirmedProvider);
    ref.invalidate(adminPendingProvider);
    ref.invalidate(adminShopsProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final members = ref.watch(adminMembersProvider(shop.shopId));
    final unconfirmed = ref.watch(adminUnconfirmedProvider);
    final pending = ref.watch(adminPendingProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ShopCard(
          key: const ValueKey('pendingCard'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardTitle('بانتظار الموافقة'),
              pending.when(
                loading: () => const Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator())),
                error: (e, _) => Text(e is DataException ? e.messageAr : 'تعذّر الاتصال بالسيرفر', style: TextStyle(color: c.danger)),
                data: (list) => list.isEmpty
                    ? Text('لا توجد حسابات جديدة بانتظار الموافقة', key: const ValueKey('noPending'), textAlign: TextAlign.center, style: TextStyle(color: c.label, fontSize: 13))
                    : Column(
                        children: [
                          for (final u in list)
                            Padding(
                              key: ValueKey('pu_${u.id}'),
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(u.email, textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w500)),
                                        Text(adminDateTime(u.createdAt), style: TextStyle(fontSize: 12, color: c.label)),
                                      ],
                                    ),
                                  ),
                                  PillButton('موافقة', key: ValueKey('approve_${u.id}'), size: BtnSize.xs, onPressed: () => _approve(context, ref, u)),
                                  const SizedBox(width: 6),
                                  PillButton(
                                    'رفض',
                                    key: ValueKey('reject_${u.id}'),
                                    kind: BtnKind.danger,
                                    size: BtnSize.xs,
                                    onPressed: () async {
                                      final ok = await confirmDialog(context, title: 'رفض الحساب', message: 'رفض ${u.email}؟ لن يتمكن من الدخول إلى أي محل.', confirmLabel: 'رفض', danger: true);
                                      if (!ok || !context.mounted) return;
                                      if (await adminRun(context, () => ref.read(adminRepoProvider).rejectUser(u.id), done: 'رُفض')) _refresh(ref);
                                    },
                                  ),
                                  AdminAccountMenu(userId: u.id, email: u.email, confirmed: true),
                                ],
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
        members.when(
          loading: () => const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator())),
          error: (e, _) => ShopCard(child: Text(e is DataException ? e.messageAr : 'تعذّر الاتصال بالسيرفر', textAlign: TextAlign.center, style: TextStyle(color: c.danger))),
          data: (list) => list.isEmpty
              ? const ShopCard(child: Text('لا يوجد موظفون', textAlign: TextAlign.center))
              : ListCard(
                  children: [
                    for (final m in list)
                      ListRow(
                        key: ValueKey('am_${m.id}'),
                        leading: IconBox(m.blocked ? Icons.block : Icons.person_outline, soft: !m.blocked, round: true),
                        title: m.member.email,
                        subtitle: [
                          '${m.member.role.labelAr} · أضافه: ${m.addedByEmail ?? '—'} · ${adminDate(m.member.createdAt)}',
                          'آخر دخول: ${m.lastLoginAt == null ? 'لم يدخل بعد' : adminDateTime(m.lastLoginAt)}',
                          if (m.member.accessUntil != null) 'صلاحية لحد ${m.member.accessUntil} (من صاحب المحل)',
                          if (m.blocked && m.member.blockedReason.isNotEmpty) 'سبب الإيقاف: ${m.member.blockedReason}',
                        ].join('\n'),
                        trailing: m.blocked
                            ? const TagPill('موقوف', kind: TagKind.debt)
                            : !m.member.active
                            ? const TagPill('معطّل')
                            : m.member.pending
                            ? const TagPill('بانتظار أول دخول')
                            : null,
                        onTap: () => _openMember(context, ref, m),
                      ),
                  ],
                ),
        ),
        PillButton('إضافة موظف', key: const ValueKey('amAdd'), kind: BtnKind.ghost, block: true, onPressed: () => _addMember(context, ref)),
        const SizedBox(height: 16),
        ShopCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardTitle('حسابات غير مؤكدة'),
              unconfirmed.when(
                loading: () => const Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator())),
                error: (e, _) => Text(e is DataException ? e.messageAr : 'تعذّر الاتصال بالسيرفر', style: TextStyle(color: c.danger)),
                data: (list) => list.isEmpty
                    ? Text('لا توجد حسابات بانتظار التأكيد', key: const ValueKey('noUnconfirmed'), textAlign: TextAlign.center, style: TextStyle(color: c.label, fontSize: 13))
                    : Column(
                        children: [
                          for (final u in list)
                            Padding(
                              key: ValueKey('uc_${u.id}'),
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(u.email, textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w500)),
                                        Text('${adminDateTime(u.createdAt)} · ${u.invited ? 'مضاف إلى محل' : 'غير مضاف إلى أي محل'}', style: TextStyle(fontSize: 12, color: c.label)),
                                      ],
                                    ),
                                  ),
                                  PillButton(
                                    'تأكيد الحساب',
                                    key: ValueKey('confirm_${u.id}'),
                                    size: BtnSize.xs,
                                    onPressed: () async {
                                      final ok = await confirmDialog(context, title: 'تأكيد الحساب', message: 'تأكيد إيميل ${u.email} بدون رسالة التأكيد؟', confirmLabel: 'تأكيد');
                                      if (!ok || !context.mounted) return;
                                      if (await adminRun(context, () => ref.read(adminRepoProvider).confirmEmail(u.email), done: 'تأكد الحساب ✓')) _refresh(ref);
                                    },
                                  ),
                                  AdminAccountMenu(userId: u.id, email: u.email, confirmed: false, onChanged: () => _refresh(ref)),
                                ],
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _approve(BuildContext context, WidgetRef ref, PendingUser u) =>
      showShopSheet<void>(context, (ctx) => _ApproveSheet(user: u, shop: shop, onDone: () => _refresh(ref)));

  Future<void> _addMember(BuildContext context, WidgetRef ref) =>
      showShopSheet<void>(context, (ctx) => _AddMemberSheet(shop: shop, onDone: () => _refresh(ref)));

  Future<void> _openMember(BuildContext context, WidgetRef ref, AdminMember m) =>
      showShopSheet<void>(context, (ctx) => _MemberSheet(shop: shop, m: m, onDone: () => _refresh(ref)));
}

/// Approve a sign-up: shop (defaults to the selected one) and role (owner or staff).
class _ApproveSheet extends ConsumerStatefulWidget {
  const _ApproveSheet({required this.user, required this.shop, required this.onDone});
  final PendingUser user;
  final ShopLicense shop;
  final VoidCallback onDone;
  @override
  ConsumerState<_ApproveSheet> createState() => _ApproveSheetState();
}

class _ApproveSheetState extends ConsumerState<_ApproveSheet> {
  late String _shopId = widget.shop.shopId;
  Role _role = Role.sales;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final shops = ref.watch(adminShopsProvider).value ?? [widget.shop];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SheetTitle('موافقة على حساب'),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(widget.user.email, textDirection: TextDirection.ltr, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w500)),
        ),
        if (shops.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Seg<String>(key: const ValueKey('apShop'), options: [for (final s in shops) (s.shopId, s.nameAr)], value: _shopId, onChanged: (v) => setState(() => _shopId = v)),
          ),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Seg<bool>(
            key: const ValueKey('apKind'),
            options: const [(true, 'مالك'), (false, 'موظف')],
            value: _role == Role.owner,
            onChanged: (o) => setState(() => _role = o ? Role.owner : Role.sales),
          ),
        ),
        if (_role != Role.owner)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(children: [const Text('الصلاحية'), const Spacer(), RoleSelect(value: _role, roles: ownerGrantableRoles, onChanged: (r) => setState(() => _role = r))]),
          ),
        PillButton(_busy ? 'جارٍ الحفظ…' : 'موافقة', key: const ValueKey('apSave'), block: true, onPressed: _busy
            ? null
            : () async {
                setState(() => _busy = true);
                final ok = await adminRun(context, () => ref.read(adminRepoProvider).approveUser(userId: widget.user.id, shopId: _shopId, role: _role), done: 'تم القبول ✓ — يمكنه الدخول الآن');
                if (!mounted) return;
                setState(() => _busy = false);
                if (ok) {
                  widget.onDone();
                  if (context.mounted) Navigator.pop(context);
                }
              }),
      ],
    );
  }
}

class _AddMemberSheet extends ConsumerStatefulWidget {
  const _AddMemberSheet({required this.shop, required this.onDone});
  final ShopLicense shop;
  final VoidCallback onDone;
  @override
  ConsumerState<_AddMemberSheet> createState() => _AddMemberSheetState();
}

class _AddMemberSheetState extends ConsumerState<_AddMemberSheet> {
  final _email = TextEditingController();
  Role _role = Role.sales;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SheetTitle('إضافة موظف'),
      LabeledField(label: 'الإيميل', controller: _email, numeric: true, keyboardType: TextInputType.emailAddress, hint: 'name@example.com', fieldKey: const ValueKey('amEmail')),
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(children: [const Text('الصلاحية'), const Spacer(), RoleSelect(value: _role, onChanged: (r) => setState(() => _role = r))]),
      ),
      ErrorLine(_error),
      PillButton('إضافة', key: const ValueKey('amAddSave'), block: true, onPressed: () async {
        final e = _email.text.trim().toLowerCase();
        if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e)) {
          setState(() => _error = 'الإيميل غير صحيح');
          return;
        }
        if (await adminRun(context, () => ref.read(adminRepoProvider).saveMember(shopId: widget.shop.shopId, email: e, role: _role), done: 'تمت الإضافة ✓')) {
          widget.onDone();
          if (context.mounted) Navigator.pop(context);
        }
      }),
    ],
  );
}

class _MemberSheet extends ConsumerStatefulWidget {
  const _MemberSheet({required this.shop, required this.m, required this.onDone});
  final ShopLicense shop;
  final AdminMember m;
  final VoidCallback onDone;
  @override
  ConsumerState<_MemberSheet> createState() => _MemberSheetState();
}

class _MemberSheetState extends ConsumerState<_MemberSheet> {
  late final _reason = TextEditingController(text: widget.m.member.blockedReason);

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _act(Future<void> Function() f, String done) async {
    if (await adminRun(context, f, done: done)) {
      widget.onDone();
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final m = widget.m, mm = m.member, shop = widget.shop;
    final repo = ref.read(adminRepoProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(mm.email),
        KvRow('الصلاحية', mm.role.labelAr),
        KvRow('أضافه', m.addedByEmail ?? '—'),
        KvRow('تاريخ الإضافة', adminDateTime(mm.createdAt)),
        KvRow('آخر دخول', m.lastLoginAt == null ? 'لم يدخل بعد' : adminDateTime(m.lastLoginAt)),
        if (mm.accessUntil != null) KvRow('صلاحية لحد', mm.accessUntil!),
        if (m.blocked) KvRow('موقوف من', adminDateTime(mm.blockedAt), valueColor: c.danger),
        const SizedBox(height: 12),
        if (m.blocked) ...[
          if (mm.blockedReason.isNotEmpty)
            Padding(padding: const EdgeInsets.only(bottom: 10), child: Text('السبب: ${mm.blockedReason}', style: TextStyle(color: c.danger))),
          PillButton('رفع الإيقاف', key: const ValueKey('amUnblock'), block: true, onPressed: () => _act(() => repo.setBlocked(mm.id, blocked: false), 'رُفع الإيقاف ✓')),
        ] else ...[
          LabeledField(label: 'سبب الإيقاف (اختياري)', controller: _reason, fieldKey: const ValueKey('amReason')),
          PillButton('إيقاف الحساب', key: const ValueKey('amBlock'), kind: BtnKind.danger, block: true, onPressed: () => _act(() => repo.setBlocked(mm.id, blocked: true, reason: _reason.text), 'أُوقف الحساب')),
        ],
        const SizedBox(height: 14),
        Row(
          children: [
            Text('الصلاحية', style: TextStyle(color: c.label)),
            const Spacer(),
            RoleSelect(value: mm.role, onChanged: (r) => _act(() => repo.saveMember(shopId: shop.shopId, memberId: mm.id, email: mm.email, role: r, active: mm.active), 'تم ✓')),
          ],
        ),
        const SizedBox(height: 10),
        if (mm.userId != null) ...[
          PillButton(
            'تغيير كلمة السر',
            key: const ValueKey('amPassword'),
            kind: BtnKind.ghost,
            size: BtnSize.sm,
            block: true,
            onPressed: () => showAdminSetPasswordDialog(context, userId: mm.userId!, email: mm.email),
          ),
          const SizedBox(height: 10),
        ],
        Row(
          children: [
            Expanded(
              child: PillButton(mm.active ? 'تعطيل' : 'تفعيل', kind: BtnKind.ghost, size: BtnSize.sm, onPressed: () => _act(() => repo.saveMember(shopId: shop.shopId, memberId: mm.id, email: mm.email, role: mm.role, active: !mm.active), 'تم ✓')),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: PillButton('إزالة', key: const ValueKey('amRemove'), kind: BtnKind.danger, size: BtnSize.sm, onPressed: () async {
                final ok = await confirmDialog(context, title: 'إزالة موظف', message: 'إزالة ${mm.email} من ${shop.nameAr}؟', confirmLabel: 'إزالة', danger: true);
                if (ok && mounted) await _act(() => repo.removeMember(mm.id), 'تمت الإزالة');
              }),
            ),
          ],
        ),
      ],
    );
  }
}
