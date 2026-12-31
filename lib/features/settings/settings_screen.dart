import 'package:gold_shop_app/features/diamond/opportunity_page.dart';
import 'package:gold_shop_app/features/diamond/vip_page.dart';
import 'package:gold_shop_app/features/settings/pages/day_summary_page.dart';
import 'package:gold_shop_app/features/diamond/seasons_page.dart';
import 'package:gold_shop_app/features/diamond/diamond_page.dart';
import 'package:gold_shop_app/features/diamond/study_page.dart';
import 'package:gold_shop_app/features/diamond/wealth_page.dart';
import 'package:gold_shop_app/features/diamond/shield_page.dart';
import 'package:gold_shop_app/features/diamond/expert_page.dart';
import 'package:gold_shop_app/features/branches/transfer_page.dart';
import 'package:gold_shop_app/features/branches/branch_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/core/layout/adaptive.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/sync/app_look.dart';
import 'package:gold_shop_app/features/devices/devices_page.dart';
import 'package:gold_shop_app/features/admin/admin_screen.dart';
import 'package:gold_shop_app/features/pieces/pieces_page.dart';
import 'package:gold_shop_app/features/sales/widgets/ui.dart' show showAppSheet;
import 'package:gold_shop_app/features/storage/storage_page.dart';
import 'package:gold_shop_app/features/storage/storage_providers.dart';
import 'package:gold_shop_app/features/support_chat/support_chat_page.dart';
import 'package:gold_shop_app/features/support_chat/support_notice.dart';
import 'package:gold_shop_app/features/tools/locked_tool.dart';
import 'package:material_ui/material_ui.dart';

import 'domain/dates.dart';
import 'domain/stock_logic.dart';
import 'pages/about_page.dart';
import 'pages/account_sheets.dart';
import 'pages/activity_page.dart';
import 'pages/cash_close_page.dart';
import 'pages/employees_page.dart';
import 'pages/expenses_page.dart';
import 'pages/prices_page.dart';
import 'pages/security_page.dart';
import 'pages/stock_page.dart';
import 'pages/zakat_page.dart';
import 'settings_providers.dart';
import 'widgets/kit.dart';
import 'widgets/look_button.dart';
import 'package:gold_shop_app/features/workshop/workshop_providers.dart' show toolGramsProvider;
import 'package:gold_shop_app/features/diamond/album_page.dart';
import 'package:gold_shop_app/features/diamond/showcase_page.dart';

/// الإعدادات tab: three collapsed groups (أدوات المحل / الأمان والفريق / التطبيق).
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _open = <String, bool>{};

  /// «العملة» of the showcase: every amount, typed or shown, follows it.
  Future<void> _pickCurrency() async {
    final picked = await showAppSheet<DisplayCurrency>(
      context,
      title: 'اختيار العملة',
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final d in LocalCur.showcase ? DisplayCurrency.values : const [DisplayCurrency.usd, DisplayCurrency.syp])
            ListTile(
              key: ValueKey('currency_${d.code}'),
              title: Text(d.labelAr, style: TextStyle(fontWeight: d == DispCur.cur ? FontWeight.w700 : FontWeight.w400)),
              subtitle: Text(d.symbol),
              trailing: d == DispCur.cur ? const Icon(Icons.check_rounded) : null,
              onTap: () => Navigator.of(ctx).pop(d),
            ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    final prefs = ref.read(shopSettingsProvider).value ?? const ShopSettings();
    try {
      await ref.read(settingsRepoProvider).save(prefs.withDisplayCurrency(picked));
      if (mounted) showToast(context, 'تم حفظ العملة ✓');
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    }
  }

  void _push(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  /// A settings tool the shop's plan keeps closed (`settings_tools`).
  void _locked() => showToast(context, settingsToolLockedMessage);

  /// «الدعم الفني» (owner only): allow / stop tech support seeing the numbers.
  Future<void> _toggleSupport(bool visible) async {
    final svc = ref.read(supportAccessServiceProvider);
    if (svc == null) return;
    try {
      await svc.setVisible(!visible);
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    }
  }

  Future<void> _logout() async {
    final name = ref.read(currentUserProvider)?.displayName ?? '';
    final ok = await confirmDialog(context, title: 'تسجيل الخروج', message: tx('هل تريد الخروج من حساب $name؟', 'هل تريد تسجيل الخروج من حساب $name؟'), confirmLabel: 'خروج', danger: true);
    if (ok) await ref.read(authServiceProvider).signOut();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final shop = ref.watch(shopConfigProvider);
    final user = ref.watch(currentUserProvider);
    final role = user?.role;
    final canSee = role?.canEditSettings ?? false;
    final version = ref.watch(appVersionProvider);
    final branches = watchBranches(ref);
    final today = ref.watch(todayProvider);
    final lock = ref.watch(appLockProvider);
    final look = ref.watch(appLookProvider);

    // Only subscribe to the data the groups need once the user may see them.
    final opening = canSee ? ref.watch(stockOpeningProvider).value ?? const <int, double>{} : const <int, double>{};
    final purchases = canSee ? ref.watch(allPurchasesProvider).value ?? const <Purchase>[] : const <Purchase>[];
    final sales = canSee ? ref.watch(allSalesProvider).value ?? const <Sale>[] : const <Sale>[];
    final monthExp = canSee ? ref.watch(monthExpensesProvider(today.substring(0, 7))).value ?? const <Expense>[] : const <Expense>[];
    final members = canSee ? ref.watch(membersProvider).value ?? const <Member>[] : const <Member>[];
    final activity = canSee ? ref.watch(activityLogProvider).value ?? const <ActivityEntry>[] : const <ActivityEntry>[];
    // «الدعم الفني»: the shop owner only (never managers / staff, and never
    // the developer account itself).
    final isOwner = role == Role.owner && !(user?.isDeveloper ?? false);
    final devices = isOwner ? ref.watch(shopDevicesProvider).value : null;
    final supportVisible = isOwner && (ref.watch(supportNumbersVisibleProvider).value ?? false);
    final canStorage = canSee && ref.watch(canManageStorageProvider);
    final storage = canStorage ? ref.watch(storageStatusProvider).value : null;
    // Plan switches (v148): the four settings tools and automatic prices.
    final toolsOpen = ref.watch(featureOpenProvider(Features.settingsTools));
    final autoPrices = ref.watch(featureOpenProvider(Features.autoPrices));
    final accepted = ref.watch(supportAcceptedProvider);
    final tools = canSee && branches?.view == null ? ref.watch(toolGramsProvider) : null;
    final summaryPrefs = role == Role.owner && ref.watch(featureOpenProvider(Features.daySummary)) ? ref.watch(daySummaryPrefsProvider).value : null;
    VoidCallback tool(Widget page) => toolsOpen ? () => _push(page) : _locked;

    return SafeArea(
      bottom: false,
      child: ListenableBuilder(
        listenable: lock,
        builder: (context, _) {
          String stockSub() {
            final lines = stockLines(opening: opening, purchases: purchases, sales: sales, moved: (k) => branches?.moved(k, branches.view) ?? 0, tools: tools);
            String g(int k) => f2(lines.firstWhere((l) => l.karat == k).current);
            return tx('21: ${g(21)} غ · 24: ${g(24)} غ', '21: ${g(21)} جم · 24: ${g(24)} جم');
          }

          String lockSub() {
            final cfg = lock.config;
            final o = [if (cfg.face) 'Face ID', if (cfg.finger) 'البصمة', if (cfg.pin) 'PIN'];
            return o.isEmpty ? tx('القفل موقّف', 'القفل متوقف') : o.join(' · ');
          }

          final lastLog = activity.isEmpty ? null : (activity.toList()..sort((a, b) => b.at.compareTo(a.at))).first;

          final groups = <_Group>[
            _Group('tools', 'أدوات المحل', [
              if (branches != null && branches.canTransfer)
                _Row(Icons.swap_horiz, 'نقل بضاعة', () => branches.incoming.isEmpty ? 'بين الأفرع' : 'بانتظار الاستلام: ${branches.incoming.length}', () => _push(const TransferPage())),
              _Row(Icons.inventory_2_outlined, 'المخزون', stockSub, tool(const StockPage()), locked: !toolsOpen),
              if (ref.watch(piecesRepoProvider) != null)
                _Row(Icons.diamond_outlined, 'المعروضات', () => 'القطع المتوفرة: ${fCount(ref.watch(availablePiecesProvider).value?.length ?? 0)}', () => _push(const PiecesPage())),
              _Row(Icons.receipt_long_outlined, tx('المصاريف', 'المصروفات'), () => tx('هذا الشهر: ${LocalCur.money(monthExpenseTotal(monthExp, today.substring(0, 7)))}', 'هذا الشهر: ${LocalCur.money(monthExpenseTotal(monthExp, today.substring(0, 7)))}'), tool(const ExpensesPage()), locked: !toolsOpen),
              _Row(Icons.payments_outlined, 'إغلاق الصندوق اليومي', () => 'مبيعات اليوم: ${LocalCur.money(sales.where((s) => s.date == today && s.counts).fold<double>(0, (a, s) => a + s.receivedUsd))}', tool(const CashClosePage()), locked: !toolsOpen),
              _Row(Icons.calculate_outlined, 'حاسبة زكاة الذهب', () => tx('النصاب والحول وموعد الزكاة', 'الحد الأدنى والحول وموعد الزكاة'), () => _push(const ZakatPage())),
            ]),
            if (role == Role.owner && !ref.watch(numbersMaskedProvider))
              _Group('extra', 'أدوات إضافية', [
                _Row(Icons.query_stats_rounded, 'دراسة الجدوى', () => 'كم تبيع لتغطي مصروفاتك', tool(const StudyPage()), locked: !toolsOpen),
                if (ref.watch(featureOpenProvider(Features.wealth)))
                  _Row(Icons.balance_rounded, wealthName, () => wealthSub(), () => _push(const WealthPage())),
                if (ref.watch(featureOpenProvider(Features.shield)))
                  _Row(Icons.shield_moon_outlined, shieldName, () => 'الذهب الذي تحتاج شراءه بدل ما بعته', () => _push(const ShieldPage())),
                if (ref.watch(featureOpenProvider(Features.expertEye)) && ref.watch(piecesRepoProvider) != null)
                  _Row(Icons.visibility_outlined, expertName, () => 'رأس المال المتوقف في الواجهة', () => _push(const ExpertPage())),
                if (ref.watch(featureOpenProvider(Features.daySummary)))
                  _Row(Icons.nightlight_outlined, 'ملخص اليوم', () => summaryPrefs == null ? '—' : (summaryPrefs.enabled ? 'كل يوم ${dayHour(summaryPrefs.hour)}' : 'متوقفة'), () => _push(const DaySummaryPage())),
                if (ref.watch(featureOpenProvider(Features.opportunity)))
                  _Row(Icons.gps_fixed_rounded, opportunityName, () => 'تنبيه عند السعر الذي تنتظره', () => _push(const OpportunityPage())),
                if (ref.watch(featureOpenProvider(Features.vip)))
                  _Row(Icons.event_outlined, occasionsName, () => 'أعياد عملائك ومناسباتك القادمة', () => _push(const VipPage())),
                if (ref.watch(featureOpenProvider(Features.showcase)) && ref.watch(piecesRepoProvider) != null)
                  _Row(Icons.tv_outlined, 'المعرض الحي', () => 'قطعك على شاشة المحل', () => _push(const ShowcasePage())),
                if (ref.watch(featureOpenProvider(Features.album)) && ref.watch(piecesRepoProvider) != null)
                  _Row(Icons.photo_album_outlined, 'الألبوم الخاص', () => 'رابط بقطع تختارها لعميلك', () => _push(const AlbumPage())),
                if (ref.watch(featureOpenProvider(Features.seasons)))
                  _Row(Icons.explore_outlined, seasonsName, () => 'رمضان والأعياد ومواسمك الخاصة', () => _push(const SeasonsPage())),
              ]),
            _Group('team', 'الأمان والفريق', [
              _Row(Icons.shield_outlined, 'الأمان', lockSub, () => _push(const SecurityPage())),
              _Row(Icons.group_outlined, 'الموظفون', () => '${fCount(members.length)} موظفين', () => _push(const EmployeesPage())),
              if (isOwner && (devices?.enabled ?? false))
                _Row(Icons.devices_rounded, 'الأجهزة', () => 'الموافقة على الأجهزة وقفلها', () => _push(const DevicesPage()), badge: devices!.waiting.isEmpty ? null : '${fCount(devices.waiting.length)} بانتظار الموافقة'),
              if (role?.canSeeActivity ?? false)
                _Row(Icons.format_list_bulleted, 'سجل النشاط', () => lastLog == null ? '—' : 'آخر نشاط: ${hmOf(lastLog.at)} · ${lastLog.who}', tool(const ActivityPage()), locked: !toolsOpen),
              if (isOwner && !Terms.saudi)
                _Row(
                  Icons.support_agent_outlined,
                  'الدعم الفني',
                  () => 'السماح للدعم الفني بالاطلاع على الأرقام',
                  () => _toggleSupport(supportVisible),
                  trailing: _EyeToggle(on: supportVisible),
                  chevron: false,
                ),
              if (isOwner && ref.watch(supportChatProvider) != null)
                _Row(Icons.chat_bubble_outline, tx('راسل الدعم', 'مراسلة الدعم'), () => accepted ? supportAcceptedText : tx('رسالة مباشرة للمطوّر', 'رسالة مباشرة إلى المطوّر'), () => _push(const SupportChatPage()), badge: accepted ? 'مقبول' : null),
            ]),
            _Group('app', 'التطبيق', [
              // «الشكل»: the button steps through the looks; the row itself
              // asks about following the device.
              _Row(
                Icons.light_mode_outlined,
                'الشكل',
                () => 'اضغط هنا للمزامنة مع نظام الجهاز',
                () => showLookSyncSheet(context),
                trailing: LookButton(look: look, onTap: () => AppLookChoice.step(look)),
                chevron: false,
                subLines: 2,
              ),
              _Row(Icons.payments_outlined, 'العملة', () => DispCur.cur.labelAr, _pickCurrency),
              _Row(Icons.sell_outlined, tx('الأسعار ومصدرها', 'الأسعار'), () => autoPrices ? tx('الذهب: الليرة اليوم · الصرف: الليرة الآن', 'تحديث تلقائي') : 'إدخال يدوي', () => _push(const PricesPage())),
              if (canStorage)
                _Row(
                  Icons.storage_rounded,
                  tx('مساحة السيرفر', 'مساحة الخادم'),
                  () => storage == null ? 'نسخة احتياطية وتنظيف' : tx('\u2066${storage.pct.toStringAsFixed(1)}%\u2069 مستعملة', '\u2066${storage.pct.toStringAsFixed(1)}%\u2069 مستخدمة'),
                  () => _push(const StoragePage()),
                  badge: storage == null || storage.level == StorageLevel.ok ? null : tx('قربت تمتلي', 'أوشكت على الامتلاء'),
                ),
              if (user?.isDeveloper ?? false)
                _Row(Icons.admin_panel_settings_outlined, 'لوحة المطوّر', () => tx('الترخيص والموظفين وسجل الدخول', 'الترخيص والموظفون وسجل الدخول'), () => _push(const AdminScreen())),
              _Row(Icons.info_outline, 'حول التطبيق', () => tx('v$version · الزبون #${shop.customerNo}', 'v$version · العميل #${shop.customerNo}'), () => _push(const AboutPage())),
            ]),
          ];

          final shopCard = ShopCard(
            child: Row(
              children: [
                Container(
                  width: 64,
                  height: 64,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(color: c.dark ? Colors.white : c.value, borderRadius: BorderRadius.circular(16)),
                  child: Image.asset(shop.logoAsset, fit: BoxFit.contain, errorBuilder: (_, _, _) => const SizedBox()),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(shop.nameAr, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17, color: c.value)),
                      Text(user == null ? '—' : '${user.displayName} · ${user.email}', key: const ValueKey('setWho'), textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: TextStyle(fontSize: 13, color: c.label)),
                      const SizedBox(height: 4),
                      if (role != null)
                        branches == null ? TagPill(role.labelAr) : Text(branchLine(branches, role), key: const ValueKey('branchLine'), style: TextStyle(fontSize: 11, color: c.label)),
                    ],
                  ),
                ),
              ],
            ),
          );
          final groupTiles = <Widget>[
            if (!canSee)
              ShopCard(
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text(tx('الإعدادات متاحة لحساب المدير فقط.\nصلاحيتك: ${role?.labelAr ?? '—'}', 'الإعدادات متاحة لحساب المدير فقط.\nصلاحيتك: ${role?.labelAr ?? '—'}'), key: const ValueKey('noSettings'), textAlign: TextAlign.center, style: TextStyle(color: c.label)),
                ),
              )
            else
              for (final g in groups)
                _GroupTile(
                  key: ValueKey('group_${g.id}'),
                  group: g,
                  open: _open[g.id] ?? false,
                  onToggle: () => setState(() => _open[g.id] = !(_open[g.id] ?? false)),
                ),
          ];
          final accountAndOut = <Widget>[
            if (user != null) AccountCard(email: user.email),
            PillButton('تسجيل الخروج', kind: BtnKind.danger, block: true, onPressed: _logout),
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text('${shop.nameAr} · v$version', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: c.label)),
            ),
          ];
          final title = Padding(padding: const EdgeInsets.only(bottom: 14), child: Text('الإعدادات', style: Theme.of(context).textTheme.headlineLarge));
          final desktop = isDesktopLayout(context);
          return SingleChildScrollView(
            padding: desktop ? const EdgeInsets.fromLTRB(24, 22, 24, 24) : const EdgeInsets.fromLTRB(16, 16, 16, 24),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: desktop ? desktopPageWidth : 560),
                child: desktop
                    // Desktop: shop / account column beside the settings groups.
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          title,
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: 340,
                                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [shopCard, ...accountAndOut]),
                              ),
                              const SizedBox(width: 20),
                              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: groupTiles)),
                            ],
                          ),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [title, shopCard, ...groupTiles, ...accountAndOut],
                      ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Row {
  const _Row(this.icon, this.title, this.sub, this.onTap, {this.badge, this.trailing, this.chevron = true, this.locked = false, this.subLines = 1});
  final IconData icon;
  final String title;
  final String Function() sub;
  final VoidCallback onTap;
  final String? badge;
  final Widget? trailing;
  final bool chevron;
  final int subLines;

  /// Closed by the shop's plan: small tilted lock on the icon (as the shop
  /// tools), a tap only says so.
  final bool locked;
}

/// Eye switch of «الدعم الفني»: open eye = tech support may see the numbers.
class _EyeToggle extends StatelessWidget {
  const _EyeToggle({required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Semantics(
      toggled: on,
      label: on ? 'الأرقام ظاهرة للدعم الفني' : 'الأرقام مخفية عن الدعم الفني',
      child: AnimatedContainer(
        key: const ValueKey('supportEye'),
        duration: const Duration(milliseconds: 200),
        width: 52,
        height: 32,
        decoration: BoxDecoration(
          color: on ? c.primary : c.soft,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: on ? c.primary : c.line, width: .5),
        ),
        child: Icon(on ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18, color: on ? c.onPrimary : c.label),
      ),
    );
  }
}

class _Group {
  const _Group(this.id, this.title, this.rows);
  final String id;
  final String title;
  final List<_Row> rows;
}

/// Collapsed group: pill header that expands into its rows.
class _GroupTile extends StatelessWidget {
  const _GroupTile({super.key, required this.group, required this.open, required this.onToggle});
  final _Group group;
  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        children: [
          Semantics(
            button: true,
            expanded: open,
            child: GestureDetector(
              key: ValueKey('groupHeader_${group.id}'),
              behavior: HitTestBehavior.opaque,
              onTap: onToggle,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                height: 52,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: c.card,
                  borderRadius: open ? const BorderRadius.vertical(top: Radius.circular(16)) : BorderRadius.circular(999),
                  border: Border.all(color: c.line, width: .5),
                ),
                child: Row(
                  children: [
                    Expanded(child: Text(group.title, style: TextStyle(fontFamily: AppFonts.heading, fontSize: 16, fontWeight: FontWeight.w700, color: c.value))),
                    Text('${group.rows.length}', style: TextStyle(fontSize: 12, color: c.label)),
                    const SizedBox(width: 10),
                    AnimatedRotation(turns: open ? .5 : 0, duration: const Duration(milliseconds: 200), child: Icon(Icons.expand_more, size: 20, color: c.label)),
                  ],
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            alignment: Alignment.topCenter,
            child: open
                ? ListCard(
                    flatTop: true,
                    children: [
                      for (final r in group.rows)
                        ListRow(
                          key: ValueKey('row_${r.title}'),
                          leading: LockBadge(locked: r.locked, child: IconBox(r.icon)),
                          title: r.title,
                          subtitle: r.sub(),
                          subtitleLines: r.subLines,
                          trailing: r.trailing ?? (r.badge == null ? null : TagPill(r.badge!, kind: TagKind.paid)),
                          chevron: r.chevron,
                          onTap: r.onTap,
                        ),
                    ],
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}
