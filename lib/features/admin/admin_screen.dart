import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/settings/widgets/kit.dart';

import 'admin_events.dart';
import 'admin_members.dart';
import 'admin_providers.dart';

enum _Tab { license, members, events }

/// لوحة المطوّر: license, members (block, e-mail confirmation) and the
/// sign-in log. Reachable only with a developer e-mail (router + RPC checks).
class AdminScreen extends ConsumerStatefulWidget {
  const AdminScreen({super.key});

  @override
  ConsumerState<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends ConsumerState<AdminScreen> {
  _Tab _tab = _Tab.license;
  String? _shopId;

  Future<void> _logout() async {
    final ok = await confirmDialog(context, title: 'تسجيل الخروج', message: 'بدك تطلع من لوحة المطوّر؟', confirmLabel: 'خروج', danger: true);
    if (ok) await ref.read(authServiceProvider).signOut();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final user = ref.watch(currentUserProvider);
    final shops = ref.watch(adminShopsProvider);
    final canPop = Navigator.of(context).canPop();
    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(adminShopsProvider);
            await ref.read(adminShopsProvider.future);
          },
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        if (canPop)
                          IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: Icon(Icons.chevron_right, color: c.primaryPress)),
                        Expanded(child: Text('لوحة المطوّر', style: Theme.of(context).textTheme.headlineLarge)),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14, top: 2),
                      child: Text(user?.email ?? '', textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: TextStyle(fontSize: 13, color: c.label)),
                    ),
                    shops.when(
                      loading: () => const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
                      error: (e, _) => ShopCard(child: _ErrorRetry(e, () => ref.invalidate(adminShopsProvider))),
                      data: (list) {
                        if (list.isEmpty) return const ShopCard(child: Text('ما في محلات', textAlign: TextAlign.center));
                        final shop = list.firstWhere((s) => s.shopId == _shopId, orElse: () => list.first);
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (list.length > 1)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Seg<String>(
                                  options: [for (final s in list) (s.shopId, s.nameAr)],
                                  value: shop.shopId,
                                  onChanged: (v) => setState(() => _shopId = v),
                                ),
                              ),
                            Padding(
                              padding: const EdgeInsets.only(bottom: 14),
                              child: Seg<_Tab>(
                                key: const ValueKey('adminTabs'),
                                options: const [(_Tab.license, 'الترخيص'), (_Tab.members, 'الموظفون'), (_Tab.events, 'سجل الدخول')],
                                value: _tab,
                                onChanged: (t) => setState(() => _tab = t),
                              ),
                            ),
                            switch (_tab) {
                              _Tab.license => LicenseCard(key: ValueKey('lic_${shop.shopId}'), shop: shop),
                              _Tab.members => AdminMembersSection(shop: shop),
                              _Tab.events => const AuthEventsSection(),
                            },
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                    PillButton('تسجيل الخروج', kind: BtnKind.danger, block: true, onPressed: _logout),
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

class _ErrorRetry extends StatelessWidget {
  const _ErrorRetry(this.error, this.retry);
  final Object error;
  final VoidCallback retry;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(error is DataException ? (error as DataException).messageAr : 'تعذّر الاتصال بالسيرفر', textAlign: TextAlign.center, style: TextStyle(color: context.shop.danger)),
      const SizedBox(height: 10),
      PillButton('إعادة المحاولة', kind: BtnKind.ghost, size: BtnSize.sm, onPressed: retry),
    ],
  );
}

/// Runs [f], toasts its [DataException] message; returns true on success.
Future<bool> adminRun(BuildContext context, Future<void> Function() f, {String done = 'تم ✓'}) async {
  try {
    await f();
    if (context.mounted) showToast(context, done);
    return true;
  } on DataException catch (e) {
    if (context.mounted) showToast(context, e.messageAr);
  } catch (_) {
    if (context.mounted) showToast(context, 'صار خطأ، جرّب مرة تانية');
  }
  return false;
}

/// License: type, last day, active, note.
class LicenseCard extends ConsumerStatefulWidget {
  const LicenseCard({super.key, required this.shop});
  final ShopLicense shop;

  @override
  ConsumerState<LicenseCard> createState() => _LicenseCardState();
}

class _LicenseCardState extends ConsumerState<LicenseCard> {
  late LicenseInfo _l = widget.shop.license;
  late final _note = TextEditingController(text: _l.note);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  String get _today {
    final n = ref.read(clockProvider).now();
    return '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
  }

  Future<void> _save({bool? active}) async {
    final next = _l.copyWith(note: _note.text.trim(), active: active, until: _l.type == LicenseType.until ? () => _l.until ?? _today : () => null);
    setState(() {
      _busy = true;
      _error = null;
    });
    final repo = ref.read(adminRepoProvider);
    final ok = await adminRun(context, () => repo.setLicense(widget.shop.shopId, next), done: active == null ? 'انحفظ الترخيص ✓' : (active ? 'تفعّل الترخيص ✓' : 'توقف الترخيص'));
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (ok) _l = next;
    });
    if (ok) ref.invalidate(adminShopsProvider);
  }

  Future<void> _toggleActive() async {
    final suspend = widget.shop.license.active;
    final ok = await confirmDialog(
      context,
      title: suspend ? 'إيقاف الترخيص' : 'تفعيل الترخيص',
      message: suspend
          ? 'كل موظفين ${widget.shop.nameAr} رح يشوفوا «$licenseStoppedAr» لحد ما تفعّله. البيانات ما بتنمسح.'
          : 'المحل رح يرجع يشتغل طبيعي.',
      confirmLabel: suspend ? 'إيقاف' : 'تفعيل',
      danger: suspend,
    );
    if (ok) await _save(active: !suspend);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final saved = widget.shop.license;
    final now = ref.watch(clockProvider).now();
    final status = licenseStatusAr(saved, now);
    final bad = !saved.active || evaluateLicense(saved, checkedAt: now, now: now).verdict == LicenseVerdict.expired;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ShopCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CardTitle('ترخيص ${widget.shop.nameAr}', trailing: TagPill(status, key: const ValueKey('licStatus'), kind: bad ? TagKind.debt : TagKind.paid)),
              KvRow('الزبون', '#${widget.shop.customerNo}'),
              KvRow('الموظفون الفعّالين', '${saved.membersUsed ?? '—'}'),
              const SizedBox(height: 12),
              Seg<LicenseType>(
                key: const ValueKey('licType'),
                options: [for (final t in LicenseType.values) (t, t.labelAr)],
                value: _l.type,
                onChanged: (t) => setState(() => _l = _l.copyWith(type: t, until: () => t == LicenseType.until ? (_l.until ?? _today) : null)),
              ),
              const SizedBox(height: 12),
              if (_l.type == LicenseType.until)
                DateField(
                  key: const ValueKey('licUntil'),
                  label: 'آخر يوم بالترخيص',
                  value: _l.until ?? _today,
                  onChanged: (v) => setState(() => _l = _l.copyWith(until: () => v)),
                ),
              LabeledField(label: 'ملاحظة', controller: _note, fieldKey: const ValueKey('licNote')),
              ErrorLine(_error),
              PillButton(_busy ? 'عم نحفظ…' : 'حفظ الترخيص', key: const ValueKey('licSave'), block: true, onPressed: _busy ? null : () => _save()),
            ],
          ),
        ),
        PillButton(
          saved.active ? 'إيقاف الترخيص' : 'تفعيل الترخيص',
          key: const ValueKey('licToggle'),
          kind: saved.active ? BtnKind.danger : BtnKind.primary,
          block: true,
          onPressed: _busy ? null : _toggleActive,
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 14),
          child: Text(
            'التطبيق بيتحقق من الترخيص عند الفتح والرجوع، وبيكمل بدون نت لـ ${licenseOfflineGrace.inDays} أيام. صاحب المحل بيشوف تنبيه قبل الانتهاء بـ $licenseWarnDays أيام.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: c.label, height: 1.6),
          ),
        ),
      ],
    );
  }
}
