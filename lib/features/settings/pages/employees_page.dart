import 'package:gold_shop_app/core/layout/direction.dart';
import 'package:gold_shop_app/features/branches/branch_widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import 'package:gold_shop_app/features/tools/locked_tool.dart';

import '../data/update_service.dart';
import '../settings_providers.dart';
import '../widgets/kit.dart';
import 'activity_page.dart';

/// The plan's employee limit (`my_features().staff`) against the members
/// this device has (the synced list, so a just-added invite or a removal
/// counts at once); the server's count until the list is loaded.
StaffQuota staffQuotaOf(WidgetRef ref, {bool listen = true}) {
  final q = (listen ? ref.watch(staffQuotaProvider) : ref.read(staffQuotaProvider)).value ?? const StaffQuota();
  if (q.limit == null) return q;
  final list = (listen ? ref.watch(membersProvider) : ref.read(membersProvider)).value;
  if (list == null) return q;
  final devs = listen ? ref.watch(developerEmailsProvider) : ref.read(developerEmailsProvider);
  final used = list.where((m) => m.active && m.role != Role.owner && !devs.contains(m.email.trim().toLowerCase())).length;
  return StaffQuota(limit: q.limit, used: used);
}

/// Shows the limit message and returns true when one more employee is over
/// the plan (add / approve / invite QR).
bool staffLimitBlocks(BuildContext context, WidgetRef ref) {
  final q = staffQuotaOf(ref, listen: false);
  if (!q.full) return false;
  showToast(context, staffLimitMessage(q.limit));
  return true;
}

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

  /// Access validity of the new member: null = open.
  String? _until;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _invite() async {
    final q = staffQuotaOf(ref, listen: false);
    if (q.full) {
      setState(() => _error = staffLimitMessage(q.limit));
      return;
    }
    final em = _email.text.trim().toLowerCase();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(em)) {
      setState(() => _error = tx('الإيميل غير صحيح', 'البريد الإلكتروني غير صحيح'));
      return;
    }
    try {
      await ref.read(membersRepoProvider).invite(email: em, role: _role, accessUntil: _until);
      if (!mounted) return;
      _email.clear();
      setState(() {
        _error = null;
        _until = null;
      });
      showToast(context, tx('أُرسلت الدعوة ✓', 'تم إرسال الدعوة ✓'));
    } on DataException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
    }
  }

  Future<void> _setRole(Member m, Role r) async {
    try {
      await ref.read(membersRepoProvider).update(m.copyWith(role: r));
      if (mounted) showToast(context, tr('تم ✓'));
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    }
  }

  Future<void> _editAccess(Member u) async {
    final today = ref.read(todayProvider);
    final next = await showAccessUntilSheet(context, current: u.accessUntil, today: today, email: u.email);
    if (next == null) return; // dismissed
    try {
      await ref.read(membersRepoProvider).update(u.copyWith(accessUntil: () => next.isEmpty ? null : next));
      if (mounted) showToast(context, tr('تم ✓'));
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    }
  }

  Future<void> _remove(Member u) async {
    final ok = await confirmDialog(context, title: tr('إزالة موظف'), message: tx('إزالة ${u.email}؟ لن يتمكن من الدخول إلى المحل.', tr('إزالة {0}؟ لن يتمكن بعدها من الدخول إلى حساب المحل.', [u.email])), confirmLabel: tr('إزالة'), danger: true);
    if (!ok) return;
    try {
      await ref.read(membersRepoProvider).remove(u.id);
      if (mounted) showToast(context, tr('تمت الإزالة'));
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    }
  }

  Future<void> _pickBranch(BranchStore s, Member m) async {
    final picked = await showShopSheet<String>(context, (ctx) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetTitle(m.label),
            for (final e in BranchStore.names.entries) ListTile(key: ValueKey('mb_${e.key}'), title: Text(e.value), onTap: () => Navigator.pop(ctx, e.key)),
            // «مشاهدة التقارير»: the owner chooses one branch or all of them.
            if (m.role == Role.viewer) ListTile(key: const ValueKey('mb_all'), title: Text(tr('كل الأفرع')), onTap: () => Navigator.pop(ctx, '')),
          ],
        ));
    if (picked == null) return;
    s.allBranchMembers.remove(m.id);
    picked.isEmpty ? s.allBranchMembers.add(m.id) : s.assign(m.id, picked);
    s.show(s.view);
  }

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(currentRoleProvider);
    final manage = role?.canManageMembers ?? false;
    final c = context.shop;
    // The developer's row never shows here (the server hides it already).
    final devs = ref.watch(developerEmailsProvider);
    final me = ref.watch(currentUserProvider)?.id;
    final members = [
      for (final m in ref.watch(membersProvider).value ?? const <Member>[])
        if (!devs.contains(m.email.trim().toLowerCase()) || (me != null && m.userId == me)) m,
    ]..sort((a, b) => a.role.index.compareTo(b.role.index));
    final quota = staffQuotaOf(ref);
    final branches = watchBranches(ref);
    final owner = branches?.isOwner ?? false;
    // A picked branch lists its own people and whoever sees every branch.
    if (branches?.view case final v?) members.removeWhere((m) => m.role != Role.owner && !branches!.allBranchMembers.contains(m.id) && branches.of(m.id) != v);
    return SubPage(
      title: tr('الموظفون'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const BranchPicker(),
          ListCard(
            children: [
              for (final u in members)
                ListRow(
                  key: ValueKey('member_${u.id}'),
                  leading: IconBox(null, soft: true, round: true, text: u.label.isEmpty ? tr('؟') : String.fromCharCode(u.label.runes.first).toUpperCase()),
                  title: u.role == Role.owner ? tr('{0} · صاحب المحل', [u.label]) : u.label,
                  onTap: branches != null && owner && u.role != Role.owner ? () => _pickBranch(branches, u) : null,
                  subtitle: [
                    if (branches != null) u.role == Role.owner || branches.allBranchMembers.contains(u.id) ? tr('كل الأفرع') : BranchStore.names[branches.of(u.id)]!.replaceFirst('فرع ', ''),
                    u.pending ? tr('{0} · بانتظار أول دخول', [u.email]) : u.email,
                    if (u.accessUntil != null) accessUntilLabel(u, ref.watch(todayProvider)),
                  ].join('\n'),
                  subtitleLtr: true,
                  chevron: false,
                  trailing: u.role == Role.owner || !manage || u.blockedByDeveloper
                      ? TagPill(u.blockedByDeveloper ? tr('موقوف من المطوّر') : u.role.labelAr, kind: u.blockedByDeveloper ? TagKind.debt : TagKind.neutral)
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            RoleSelect(value: u.role, roles: ownerGrantableRoles, onChanged: (r) => _setRole(u, r)),
                            IconButton(
                              key: ValueKey('acc_${u.id}'),
                              tooltip: tr('مدة الصلاحية'),
                              icon: Icon(Icons.event_outlined, color: u.accessUntil != null && u.expiredOn(ref.watch(todayProvider)) ? c.danger : c.label),
                              onPressed: () => _editAccess(u),
                            ),
                            IconButton(
                              key: ValueKey('rm_${u.id}'),
                              tooltip: tr('إزالة'),
                              icon: Icon(Icons.close, color: c.danger),
                              onPressed: () => _remove(u),
                            ),
                          ],
                        ),
                ),
            ],
          ),
          if (branches != null && owner && members.any((m) => m.role == Role.manager))
            ShopCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CardTitle(tr('نقل البضاعة')),
                  for (final m in members.where((m) => m.role == Role.manager))
                    Row(
                      children: [
                        Expanded(child: Text(m.label)),
                        for (final (title, set, id) in [(tr('إرسال'), branches.senders, 'send'), (tr('استلام'), branches.receivers, 'recv')]) ...[
                          Text(title, style: TextStyle(fontSize: 13, color: c.label)),
                          Checkbox(
                            key: ValueKey('${id}_${m.id}'),
                            value: set.contains(m.id),
                            onChanged: (v) {
                              v! ? set.add(m.id) : set.remove(m.id);
                              branches.show(branches.view);
                            },
                          ),
                        ],
                      ],
                    ),
                ],
              ),
            ),
          // Plan (v148): «الموظفين: 1 من 1» only when the plan has a limit.
          if (quota.limit != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
              child: Text(tx('الموظفين: ${quota.used ?? 0} من ${quota.limit}', tr('الموظفون: {0} من {1}', [quota.used ?? 0, quota.limit])), key: const ValueKey('staffQuota'), style: TextStyle(fontSize: 12, color: c.label)),
            ),
          if (manage) ...[
            const JoinRequestsCard(),
            const UnconfirmedStaffCard(),
            ShopCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CardTitle(tr('إضافة موظف')),
                  LabeledField(label: tx('إيميل الموظف', 'البريد الإلكتروني للموظف'), controller: _email, numeric: true, keyboardType: TextInputType.emailAddress, hint: 'name@example.com', fieldKey: const ValueKey('emEmail')),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(
                      children: [
                        Text(tr('الصلاحية'), style: TextStyle(color: c.label)),
                        const Spacer(),
                        RoleSelect(key: const ValueKey('emRole'), value: _role, roles: ownerGrantableRoles, onChanged: (r) => setState(() => _role = r)),
                      ],
                    ),
                  ),
                  AccessUntilPicker(
                    key: const ValueKey('emUntil'),
                    value: _until,
                    today: ref.watch(todayProvider),
                    onChanged: (v) => setState(() => _until = v),
                  ),
                  ErrorLine(_error),
                  PillButton(tr('إرسال دعوة'), block: true, onPressed: _invite),
                  if (!Terms.saudi) Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(tr('يدخل الموظف بالبريد نفسه (Google أو بريد وكلمة سر) ولا يرى إلا ما تسمح له به.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: c.label)),
                  ),
                ],
              ),
            ),
            PillButton(tr('دعوة موظف (QR)'), block: true, onPressed: () {
              if (!staffLimitBlocks(context, ref)) showInviteQr(context, ref);
            }),
            const SizedBox(height: 10),
          ],
          if (role?.canSeeActivity ?? false)
            PillButton(
              tr('سجل النشاط'),
              kind: BtnKind.ghost,
              block: true,
              // Plan (`settings_tools` closed): the log stays shut.
              onPressed: () {
                if (!ref.read(featureOpenProvider(Features.settingsTools))) return showToast(context, settingsToolLockedMessage);
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ActivityPage()));
              },
            ),
        ],
      ),
    );
  }
}

/// Registers a new one-time code with the server, then shows the invite QR
/// for `…/<shop>/?join=<code>` with copy / share buttons. Whoever uses it
/// lands in this shop's «طلبات الانضمام» for the owner to approve.
Future<void> showInviteQr(BuildContext context, WidgetRef ref) async {
  final shop = ref.read(shopConfigProvider);
  final String code;
  try {
    code = await ref.read(invitesRepoProvider).create();
  } on DataException catch (e) {
    if (context.mounted) showToast(context, e.messageAr);
    return;
  }
  if (!context.mounted) return;
  final url = inviteUrl(shop.shopId, code);
  final msg = tr('انضم لمحل {0} على التطبيق: {1} — رمز الدعوة: {2}', [shop.nameAr, url, code]);
  await showShopSheet<void>(context, (ctx) {
    final c = ctx.shop;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(tr('دعوة موظف')),
        Text(tx('خلّي الموظف يصوّر الرمز بكاميرا الموبايل', 'اطلب من الموظف مسح الرمز بكاميرا الجوال'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: c.label)),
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
        const SizedBox(height: 12),
        PillButton(tr('مشاركة الرابط'), kind: BtnKind.wa, block: true, onPressed: () => SharePlus.instance.share(ShareParams(text: msg))),
        const SizedBox(height: 10),
        PillButton(
          tr('نسخ الرابط'),
          kind: BtnKind.ghost,
          block: true,
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: url));
            if (ctx.mounted) showToast(ctx, tr('تم النسخ ✓'));
          },
        ),
        const SizedBox(height: 10),
        PillButton(tr('إغلاق'), kind: BtnKind.ghost, block: true, onPressed: () => Navigator.pop(ctx)),
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(tx('الرمز لمرة واحدة ولمدة 7 أيام. يُنزّل الموظف التطبيق وينشئ حساباً ويكتب الرمز — ثم توافق عليه من «طلبات الانضمام».', 'الرمز صالح لاستخدام واحد ولمدة 7 أيام. يحمّل الموظف التطبيق وينشئ حساباً ثم يُدخل الرمز، وبعدها توافق عليه من «طلبات الانضمام».'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: c.label)),
        ),
      ],
    );
  });
}

/// Accounts that used this shop's invite code or signed up in the app and
/// have no shop yet (owner only; the server never returns another shop's
/// requests).
final joinRequestsProvider = FutureProvider.autoDispose<List<JoinRequest>>((ref) => ref.watch(invitesRepoProvider).requests());

/// «طلبات الانضمام»: approve (role + access date) or reject. Hidden when empty.
class JoinRequestsCard extends ConsumerWidget {
  const JoinRequestsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final list = ref.watch(joinRequestsProvider).value ?? const <JoinRequest>[];
    if (list.isEmpty) return const SizedBox.shrink();
    return ShopCard(
      key: const ValueKey('joinRequests'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardTitle(tr('طلبات الانضمام')),
          for (final r in list)
            Padding(
              key: ValueKey('jr_${r.userId}'),
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: r.isSignup
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(r.email, textDirection: TextDirection.ltr, textAlign: startSide, style: TextStyle(fontWeight: FontWeight.w500, color: c.value)),
                              Text(tx('سجّل بالبرنامج', 'سجّل في التطبيق'), key: ValueKey('jrSignup_${r.userId}'), style: TextStyle(fontSize: 11, color: c.label)),
                            ],
                          )
                        : Text(r.email, textDirection: TextDirection.ltr, textAlign: startSide, style: TextStyle(fontWeight: FontWeight.w500, color: c.value)),
                  ),
                  PillButton(tr('موافقة'), key: ValueKey('jrOk_${r.userId}'), size: BtnSize.xs, onPressed: () {
                    if (!staffLimitBlocks(context, ref)) showShopSheet<void>(context, (_) => _ApproveJoinSheet(request: r));
                  }),
                  const SizedBox(width: 6),
                  PillButton(
                    tr('رفض'),
                    key: ValueKey('jrNo_${r.userId}'),
                    kind: BtnKind.danger,
                    size: BtnSize.xs,
                    onPressed: () async {
                      final ok = await confirmDialog(context, title: tr('رفض الطلب'), message: tr('رفض {0}؟', [r.email]), confirmLabel: tr('رفض'), danger: true);
                      if (!ok) return;
                      try {
                        await ref.read(invitesRepoProvider).reject(r.userId);
                        ref.invalidate(joinRequestsProvider);
                        if (context.mounted) showToast(context, tx('رُفض', 'تم الرفض'));
                      } on DataException catch (e) {
                        if (context.mounted) showToast(context, e.messageAr);
                      }
                    },
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ApproveJoinSheet extends ConsumerStatefulWidget {
  const _ApproveJoinSheet({required this.request});
  final JoinRequest request;
  @override
  ConsumerState<_ApproveJoinSheet> createState() => _ApproveJoinSheetState();
}

class _ApproveJoinSheetState extends ConsumerState<_ApproveJoinSheet> {
  Role _role = Role.sales;
  String? _until;
  bool _busy = false;
  String? _error;

  Future<void> _save() async {
    final q = staffQuotaOf(ref, listen: false);
    if (q.full) {
      setState(() => _error = staffLimitMessage(q.limit));
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(invitesRepoProvider).approve(widget.request.userId, _role, accessUntil: _until);
      ref.invalidate(joinRequestsProvider);
      if (!mounted) return;
      showToast(context, tx('تم القبول ✓ — يمكنه الدخول الآن', 'تم القبول ✓ — يمكنه الدخول الآن'));
      Navigator.pop(context);
    } on DataException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(tr('موافقة على موظف')),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(widget.request.email, textDirection: TextDirection.ltr, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w500)),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(children: [Text(tr('الصلاحية'), style: TextStyle(color: c.label)), const Spacer(), RoleSelect(key: const ValueKey('jrRole'), value: _role, roles: ownerGrantableRoles, onChanged: (r) => setState(() => _role = r))]),
        ),
        AccessUntilPicker(value: _until, today: ref.watch(todayProvider), onChanged: (v) => setState(() => _until = v)),
        ErrorLine(_error),
        PillButton(_busy ? tx('جارٍ الحفظ…', 'جارٍ الحفظ…') : tr('موافقة'), key: const ValueKey('jrSave'), block: true, onPressed: _busy ? null : _save),
      ],
    );
  }
}

final unconfirmedStaffProvider = FutureProvider.autoDispose<List<UnconfirmedStaff>>((ref) => ref.watch(invitesRepoProvider).unconfirmed());

/// «حسابات غير مؤكدة» (switch `staff_confirm`): sign-ups that couldn't
/// confirm their e-mail; the owner confirms one and picks its role. Hidden
/// while the switch is closed.
class UnconfirmedStaffCard extends ConsumerWidget {
  const UnconfirmedStaffCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(featureOpenProvider(Features.staffConfirm))) return const SizedBox.shrink();
    final c = context.shop;
    final list = ref.watch(unconfirmedStaffProvider).value ?? const <UnconfirmedStaff>[];
    return ShopCard(
      key: const ValueKey('unconfirmedStaff'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardTitle(tr('حسابات غير مؤكدة')),
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(tx('لا توجد حسابات بانتظار التأكيد', 'لا توجد حسابات بانتظار التأكيد'), key: const ValueKey('ucEmpty'), style: TextStyle(fontSize: 12, color: c.label)),
            ),
          for (final u in list)
            Padding(
              key: ValueKey('uc_${u.userId}'),
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(u.email, textDirection: TextDirection.ltr, textAlign: startSide, style: TextStyle(fontWeight: FontWeight.w500, color: c.value)),
                        Text(u.added ? tx('مضاف عندك — ما أكّد إيميله', 'مضاف لديك — لم يؤكد بريده الإلكتروني') : tx('سجّل وما أكّد إيميله', 'مسجّل — لم يؤكد بريده الإلكتروني'), key: ValueKey('ucNote_${u.userId}'), style: TextStyle(fontSize: 11, color: c.label)),
                      ],
                    ),
                  ),
                  PillButton(tr('تأكيد'), key: ValueKey('ucOk_${u.userId}'), size: BtnSize.xs, onPressed: () {
                    if (u.added || !staffLimitBlocks(context, ref)) showShopSheet<void>(context, (_) => _ConfirmAccountSheet(account: u));
                  }),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ConfirmAccountSheet extends ConsumerStatefulWidget {
  const _ConfirmAccountSheet({required this.account});
  final UnconfirmedStaff account;
  @override
  ConsumerState<_ConfirmAccountSheet> createState() => _ConfirmAccountSheetState();
}

class _ConfirmAccountSheetState extends ConsumerState<_ConfirmAccountSheet> {
  late Role _role = ownerGrantableRoles.contains(widget.account.memberRole) ? widget.account.memberRole! : Role.sales;
  String? _until;
  bool _busy = false;
  String? _error;

  Future<void> _save() async {
    if (!widget.account.added) {
      final q = staffQuotaOf(ref, listen: false);
      if (q.full) {
        setState(() => _error = staffLimitMessage(q.limit));
        return;
      }
    }
    setState(() => _busy = true);
    try {
      await ref.read(invitesRepoProvider).confirmAccount(widget.account.userId, _role, accessUntil: _until);
      ref.invalidate(unconfirmedStaffProvider);
      ref.invalidate(joinRequestsProvider);
      if (!mounted) return;
      showToast(context, tx('تم التأكيد ✓ — يمكنه الدخول الآن', 'تم التأكيد ✓ — يمكنه الدخول الآن'));
      Navigator.pop(context);
    } on DataException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(tr('تأكيد حساب موظف')),
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(widget.account.email, textDirection: TextDirection.ltr, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w500)),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(tx('أكّد فقط إذا كنت تعرف صاحب هذا البريد — تأكيدك يُغني عن رسالة التفعيل.', 'أكّد الحساب فقط إذا كنت تعرف صاحب هذا البريد — تأكيدك يُغني عن رسالة التفعيل.'), key: const ValueKey('ucWarn'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: c.label)),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(children: [Text(tr('الصلاحية'), style: TextStyle(color: c.label)), const Spacer(), RoleSelect(key: const ValueKey('ucRole'), value: _role, roles: ownerGrantableRoles, onChanged: (r) => setState(() => _role = r))]),
        ),
        AccessUntilPicker(value: _until, today: ref.watch(todayProvider), onChanged: (v) => setState(() => _until = v)),
        ErrorLine(_error),
        PillButton(_busy ? tx('جارٍ الحفظ…', 'جارٍ الحفظ…') : tr('تأكيد'), key: const ValueKey('ucSave'), block: true, onPressed: _busy ? null : _save),
      ],
    );
  }
}

/// «صلاحية لحد 2026-12-31» / «انتهت صلاحيته (2026-11-28)».
String accessUntilLabel(Member m, String today) =>
    m.expiredOn(today) ? tr('انتهت صلاحيته ({0})', [m.accessUntil]) : tx('صلاحية لحد ${m.accessUntil}', tr('الصلاحية حتى {0}', [m.accessUntil]));

/// «مدة الصلاحية: مفتوحة / لتاريخ معيّن» with a date when limited.
class AccessUntilPicker extends StatelessWidget {
  const AccessUntilPicker({super.key, required this.value, required this.today, required this.onChanged});

  /// `yyyy-MM-dd` or null (open).
  final String? value;
  final String today;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(tr('مدة الصلاحية'), style: TextStyle(color: c.label)),
        ),
        Seg<bool>(
          key: const ValueKey('accKind'),
          options: [(false, tr('مفتوحة')), (true, tx('لتاريخ معيّن', 'حتى تاريخ محدد'))],
          value: value != null,
          onChanged: (limited) => onChanged(limited ? (value ?? today) : null),
        ),
        const SizedBox(height: 12),
        if (value != null) DateField(key: const ValueKey('accDate'), label: tr('آخر يوم'), value: value!, onChanged: onChanged),
      ],
    );
  }
}

/// Sheet to set/extend/clear a member's access date. Returns `''` for open,
/// a `yyyy-MM-dd` date, or null when dismissed.
Future<String?> showAccessUntilSheet(BuildContext context, {required String? current, required String today, required String email}) {
  String? v = current;
  return showShopSheet<String>(context, (ctx) => StatefulBuilder(
    builder: (ctx, set) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(tr('مدة الصلاحية')),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(email, textDirection: TextDirection.ltr, textAlign: TextAlign.center, style: TextStyle(color: ctx.shop.label, fontSize: 13)),
        ),
        AccessUntilPicker(value: v, today: today, onChanged: (x) => set(() => v = x)),
        PillButton(tr('حفظ'), key: const ValueKey('accSave'), block: true, onPressed: () => Navigator.pop(ctx, v ?? '')),
      ],
    ),
  ), closeButton: false);
}
