import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/theme/seasonal/seasonal_theme.dart';
import 'package:gold_shop_app/core/widgets/header_chips.dart' show SnowToggle;
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/admin/license_gate.dart' show licenseDateAr;
import 'package:gold_shop_app/features/settings/widgets/kit.dart';
import 'package:gold_shop_app/features/storage/storage_page.dart';
import 'package:gold_shop_app/features/storage/storage_providers.dart';

import 'admin_events.dart';
import 'admin_members.dart';
import 'admin_presence.dart';
import 'admin_providers.dart';
import 'backup_key_button.dart';

enum _Tab { license, members, presence, events }

/// لوحة المطوّر: license, members (block, e-mail confirmation), who is
/// online («المتصلين») and the sign-in log. Reachable only with a developer e-mail (router + RPC checks).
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
                          IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: Icon(Icons.chevron_left, color: c.primaryPress)),
                        Expanded(child: Text('لوحة المطوّر', style: Theme.of(context).textTheme.headlineLarge)),
                        // Same «ثلج» switch as the owners while a theme is on.
                        const SnowToggle(),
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
                                options: const [(_Tab.license, 'الترخيص'), (_Tab.members, 'الموظفون'), (_Tab.presence, 'المتصلين'), (_Tab.events, 'سجل الدخول')],
                                value: _tab,
                                onChanged: (t) => setState(() => _tab = t),
                              ),
                            ),
                            switch (_tab) {
                              _Tab.license => LicenseCard(key: ValueKey('lic_${shop.shopId}'), shop: shop),
                              _Tab.members => AdminMembersSection(shop: shop),
                              _Tab.presence => const PresenceCard(),
                              _Tab.events => const AuthEventsSection(),
                            },
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                    // REFERENCE §21: the shop's server space (same page as Settings).
                    if (ref.watch(canManageStorageProvider)) ...[
                      PillButton(
                        switch (ref.watch(storageStatusProvider).value) {
                          final s? => 'مساحة السيرفر · \u2066${s.pct.toStringAsFixed(1)}%\u2069',
                          null => 'مساحة السيرفر',
                        },
                        key: const ValueKey('adminStorage'),
                        kind: BtnKind.ghost,
                        block: true,
                        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const StoragePage())),
                      ),
                      const SizedBox(height: 8),
                    ],
                    const BackupKeyButton(),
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
  late final _msg = TextEditingController(text: _l.ownerMessage);
  late DateTime? _grace = widget.shop.lockGraceUntil;
  late String? _theme = widget.shop.activeTheme;
  bool _busy = false;
  /// «إشعار للموبايل»: off = the change shows inside the app only.
  bool _notify = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    _msg.dispose();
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

  /// Runs a pause / message RPC and refreshes the list.
  Future<bool> _run(Future<ShopLicense> Function(AdminRepository r) f, String done) async {
    setState(() => _busy = true);
    final repo = ref.read(adminRepoProvider);
    ShopLicense? res;
    final ok = await adminRun(context, () async => res = await f(repo), done: done);
    if (!mounted) return ok;
    setState(() {
      _busy = false;
      if (ok && res != null) _l = _l.copyWith(paused: res!.license.paused, ownerMessage: res!.license.ownerMessage);
    });
    if (ok) ref.invalidate(adminShopsProvider);
    return ok;
  }

  /// Sends a phone notification when «إشعار للموبايل» is on. A failed push
  /// never undoes the change itself.
  Future<void> _notifyIfOn(String title, String text) async {
    if (!_notify || text.trim().isEmpty) return;
    try {
      await ref.read(adminRepoProvider).pushNotify(widget.shop.shopId, title: title, text: text);
    } catch (_) {}
  }

  Future<void> _togglePause() async {
    final pause = !widget.shop.license.paused;
    final ok = await confirmDialog(
      context,
      title: pause ? 'إيقاف مؤقت' : 'استئناف',
      message: pause
          ? 'موظفين ${widget.shop.nameAr} رح يشوفوا شاشة لطيفة «التطبيق متوقف مؤقتاً» لحد ما تضغط استئناف. البيانات ما بتنمسح.'
          : 'المحل رح يرجع يشتغل طبيعي.',
      confirmLabel: pause ? 'إيقاف مؤقت' : 'استئناف',
    );
    if (ok && await _run((r) => r.setPaused(widget.shop.shopId, paused: pause), pause ? 'توقف مؤقتاً' : 'رجع يشتغل ✓')) {
      await _notifyIfOn(widget.shop.nameAr, pause ? 'التطبيق متوقف مؤقتاً' : 'رجع التطبيق يشتغل');
    }
  }

  Future<void> _sendMessage({bool clear = false}) async {
    if (clear) _msg.clear();
    final text = _msg.text;
    if (await _run((r) => r.setOwnerMessage(widget.shop.shopId, text), clear ? 'انمسحت الرسالة' : 'انبعتت الرسالة ✓') && !clear) {
      await _notifyIfOn('رسالة جديدة', text);
    }
  }

  /// «مهلة»: [days] from now, or null to cancel.
  Future<void> _setGrace(int? days) async {
    final until = days == null ? null : ref.read(clockProvider).now().add(Duration(days: days));
    setState(() => _busy = true);
    final repo = ref.read(adminRepoProvider);
    ShopLicense? res;
    final ok = await adminRun(context, () async => res = await repo.setLockGrace(widget.shop.shopId, until),
        done: days == null ? 'انلغت المهلة' : 'انعطت مهلة $days ${days > 10 ? 'يوم' : 'أيام'} ✓');
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (ok) _grace = res?.lockGraceUntil;
    });
    if (ok) ref.invalidate(adminShopsProvider);
  }

  /// «الثيمات»: switches [t] on for this shop (or off). The developer's
  /// own app follows at once; the shop's apps within minutes.
  Future<void> _setTheme(SeasonalTheme t, bool on) async {
    setState(() => _busy = true);
    final repo = ref.read(adminRepoProvider);
    ShopLicense? res;
    final ok = await adminRun(context, () async => res = await repo.setTheme(widget.shop.shopId, on ? t.id : null),
        done: on ? 'اشتغل ${t.nameAr} ✓' : 'انطفى ${t.nameAr}');
    if (ok) await ref.read(seasonalThemeStoreProvider).setActive(res?.activeTheme);
    if (ok && on) await _notifyIfOn(widget.shop.nameAr, 'شكل جديد للتطبيق: ${t.nameAr}');
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (ok) _theme = res?.activeTheme;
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
    ref.watch(todayProvider); // re-evaluate when the day changes
    final now = ref.watch(clockProvider).now();
    final status = licenseStatusAr(saved, now);
    final bad = !saved.active || saved.paused || evaluateLicense(saved, checkedAt: now, now: now).verdict == LicenseVerdict.expired;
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
              LabeledField(label: 'ملاحظة داخلية', hint: 'للمطوّر فقط — المالك ما بيشوفها', controller: _note, fieldKey: const ValueKey('licNote')),
              ErrorLine(_error),
              PillButton(_busy ? 'عم نحفظ…' : 'حفظ الترخيص', key: const ValueKey('licSave'), block: true, onPressed: _busy ? null : () => _save()),
            ],
          ),
        ),
        ShopCard(
          key: const ValueKey('notifyCard'),
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
          child: ToggleRow(
            key: const ValueKey('notifyToggle'),
            title: 'إشعار للموبايل',
            subtitle: _notify ? 'الرسالة والثيم والإيقاف بيوصلوا كمان كإشعار' : 'التغييرات بتبين جوّا التطبيق بس',
            value: _notify,
            onChanged: _busy ? null : (v) => setState(() => _notify = v),
          ),
        ),
        ShopCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardTitle('رسالة للمالك'),
              LabeledField(label: 'الرسالة', hint: 'بتظهر للمالك كشريط فوق التطبيق، وفيه يسكّرها', controller: _msg, fieldKey: const ValueKey('licMsg')),
              Row(
                children: [
                  Expanded(child: PillButton('إرسال', key: const ValueKey('licMsgSend'), size: BtnSize.sm, onPressed: _busy ? null : () => _sendMessage())),
                  const SizedBox(width: 10),
                  Expanded(
                    child: PillButton('مسح', key: const ValueKey('licMsgClear'), kind: BtnKind.ghost, size: BtnSize.sm, onPressed: _busy || saved.ownerMessage.isEmpty ? null : () => _sendMessage(clear: true)),
                  ),
                ],
              ),
            ],
          ),
        ),
        ShopCard(
          key: const ValueKey('graceCard'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CardTitle(
                'مهلة',
                trailing: TagPill(
                  _grace != null && now.isBefore(_grace!) ? 'لحد ${licenseDateAr(adminDate(_grace))}' : 'ما في',
                  key: const ValueKey('graceStatus'),
                  kind: _grace != null && now.isBefore(_grace!) ? TagKind.paid : TagKind.neutral,
                ),
              ),
              Text(
                'خلال المهلة تطبيقات المحل بتضل تسجّل حتى لو بلا نت أكتر من 10 أيام أو على نسخة قديمة. للمطوّر فقط — المالك والموظفين ما بيشوفوها.',
                style: TextStyle(fontSize: 12, color: c.label, height: 1.6),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (final (i, d) in const [3, 7, 30].indexed) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(child: PillButton('+$d', key: ValueKey('grace$d'), size: BtnSize.sm, onPressed: _busy ? null : () => _setGrace(d))),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              PillButton(
                'إلغاء المهلة',
                key: const ValueKey('graceCancel'),
                kind: BtnKind.ghost,
                size: BtnSize.sm,
                block: true,
                onPressed: _busy || _grace == null ? null : () => _setGrace(null),
              ),
            ],
          ),
        ),
        ShopCard(
          key: const ValueKey('themesCard'),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardTitle('الثيمات'),
              Text(
                'ثيم موسمي لكل تطبيقات المحل، بيوصل خلال دقايق بلا تحديث. المالك والموظفين بس بيشوفوا زر «ثلج» يطفوه أو يشغّلوه عندهم.',
                style: TextStyle(fontSize: 12, color: c.label, height: 1.6),
              ),
              for (final t in SeasonalTheme.values)
                ToggleRow(
                  key: ValueKey('theme_${t.id}'),
                  title: t.nameAr,
                  value: _theme == t.id,
                  onChanged: _busy ? null : (v) => _setTheme(t, v),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: PillButton(
            saved.paused ? 'استئناف' : 'إيقاف مؤقت',
            key: const ValueKey('licPause'),
            kind: saved.paused ? BtnKind.primary : BtnKind.ghost,
            block: true,
            onPressed: _busy ? null : _togglePause,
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
