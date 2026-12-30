import 'package:gold_shop_app/core/layout/direction.dart';
import 'package:gold_shop_app/features/install/install_button.dart' show InstallButtons;
import 'package:gold_shop_app/features/branches/owner_panel.dart';
import 'package:gold_shop_app/features/settings/widgets/trial_chip.dart';
import 'package:gold_shop_app/features/branches/transfer_page.dart';
import 'package:gold_shop_app/features/branches/branches_page.dart';
import 'package:gold_shop_app/features/diamond/album_page.dart';
import 'package:gold_shop_app/features/diamond/diamond_page.dart' show expertName, occasionsName, opportunityName, seasonsName, shieldName, wealthName, wealthSub;
import 'package:gold_shop_app/features/diamond/expert_page.dart';
import 'package:gold_shop_app/features/diamond/opportunity_page.dart';
import 'package:gold_shop_app/features/diamond/seasons_page.dart';
import 'package:gold_shop_app/features/diamond/shield_page.dart';
import 'package:gold_shop_app/features/diamond/showcase_page.dart';
import 'package:gold_shop_app/features/diamond/study_page.dart';
import 'package:gold_shop_app/features/diamond/vip_page.dart';
import 'package:gold_shop_app/features/diamond/wealth_page.dart';
import 'package:gold_shop_app/features/branches/branch_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/core/layout/adaptive.dart';
import 'package:gold_shop_app/core/layout/landscape.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/showcase.dart' show saudiModeProvider;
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
import 'pages/day_summary_page.dart';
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
import 'widgets/theme_switch.dart';
import 'package:gold_shop_app/features/workshop/workshop_providers.dart' show toolGramsProvider;

/// الإعدادات tab: collapsed groups (أدوات المحل / أدوات إضافية / الأمان والفريق / التطبيق).
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _open = <String, bool>{};

  /// Group shown beside the list (phone held sideways).
  String _pane = 'tools';

  /// «العملة» of the Saudi base app: every amount, typed or shown, follows it,
  /// and the new Syrian pound turns the whole app to the Syrian market (§74).
  Future<void> _pickCurrency() async {
    final picked = await showAppSheet<DisplayCurrency>(
      context,
      title: tr('اختيار العملة'),
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final d in shownCurrencies)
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
      if (mounted) showToast(context, tr('تم حفظ العملة ✓'));
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    }
  }

  final _themeSwitch = GlobalKey();

  /// «الثيم»: light ⇄ dark, the circle starting at the switch.
  void _flipTheme() => flipTheme(context, from: _themeSwitch);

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
    final ok = await confirmDialog(context, title: tr('تسجيل الخروج'), message: tx('هل تريد الخروج من حساب $name؟', tr('هل تريد تسجيل الخروج من حساب {0}؟', [name])), confirmLabel: tr('خروج'), danger: true);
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
    final branches = watchBranches(ref), hasBranches = ref.watch(branchStoreProvider) != null;
    final today = ref.watch(todayProvider);
    final lock = ref.watch(appLockProvider);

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
    // The owner's own tools: also for a developer account that is an owner
    // member here, as long as the shop lets support see its numbers.
    final ownerTools = role == Role.owner && !ref.watch(numbersMaskedProvider);
    final saudi = ref.watch(saudiModeProvider);
    // Devices are kept from the hub alone in the Saudi app (his word, 2026-12-27).
    final devices = isOwner && !saudi ? ref.watch(shopDevicesProvider).value : null;
    final accepted = ref.watch(supportAcceptedProvider);
    final supportVisible = isOwner && (ref.watch(supportNumbersVisibleProvider).value ?? false);
    final canStorage = canSee && ref.watch(canManageStorageProvider);
    final storage = canStorage ? ref.watch(storageStatusProvider).value : null;
    // Plan switches (v148): the four settings tools and automatic prices.
    final toolsOpen = ref.watch(featureOpenProvider(Features.settingsTools));
    final autoPrices = ref.watch(featureOpenProvider(Features.autoPrices));
    // A Syrian shop on the Saudi base, in the lira: its own sources, no Telegram.
    final pmaLine = HomeShop.saudi && ref.watch(marketProvider) == Market.syria
        ? tr('الذهب: {0} · الصرف: الليرة اليوم', [(ref.watch(shopSettingsProvider).value ?? const ShopSettings()).goldSource == GoldSourcePref.pma ? pmaShort : tr('الليرة اليوم')])
        : null;
    VoidCallback tool(Widget page, {bool? open}) => open ?? toolsOpen ? () => _push(page) : _locked;
    bool open(String key) => ref.watch(featureOpenProvider(key));
    _Row more(String key, IconData icon, String title, String sub, Widget page) => _Row(icon, title, () => sub, tool(page, open: open(key)), locked: !open(key));
    final expensesOpen = ref.watch(featureOpenProvider(Features.expenses));
    final cashOpen = ref.watch(featureOpenProvider(Features.cashbox));
    final zakatOpen = ref.watch(featureOpenProvider(Features.zakat));
    final daySummary = ref.watch(daySummaryProvider) != null;
    final summaryPrefs = ownerTools && daySummary ? ref.watch(daySummaryPrefsProvider).value : null;
    final dark = ref.watch(darkThemeProvider);
    final toolGrams = ref.watch(toolGramsProvider);

    return SafeArea(
      bottom: false,
      child: ListenableBuilder(
        listenable: lock,
        builder: (context, _) {
          String stockSub() {
            final lines = stockLines(opening: opening, purchases: purchases, sales: sales, moved: (k) => branches?.moved(k, branches.view) ?? 0, tools: toolGrams);
            String g(int k) => f2(lines.firstWhere((l) => l.karat == k).current);
            return tx('21: ${g(21)} غ · 24: ${g(24)} غ', tr('21: {0} جم · 24: {1} جم', [g(21), g(24)]));
          }

          String lockSub() {
            final cfg = lock.config;
            final o = [if (cfg.face) 'Face ID', if (cfg.finger) tr('البصمة'), if (cfg.pin) 'PIN'];
            return o.isEmpty ? tx('القفل موقّف', 'القفل متوقف') : o.join(' · ');
          }

          final lastLog = activity.isEmpty ? null : (activity.toList()..sort((a, b) => b.at.compareTo(a.at))).first;

          final groups = <_Group>[
            _Group('tools', tr('أدوات المحل'), [
              // Closed by the plan: hidden in the Syrian app (his word,
              // 2026-12-27); kept with a lock in the Saudi base app, nothing
              // disappears there (his word, 2026-12-28).
              if (ownerTools && hasBranches && open(Features.ownerPanel))
                _Row(Icons.dashboard_outlined, tr('لوحة المالك'), () => branches?.names.values.join(tr('، ')) ?? tr('شهرك وموظفوك ومخزونك'), () => _push(const OwnerPanelPage()))
              else if (ownerTools && branches != null)
                _Row(Icons.dashboard_outlined, tr('مقارنة الأداء'), () => branches.names.values.join(tr('، ')), () => _push(const OwnerPanelPage()))
              else if (ownerTools && saudi)
                _Row(Icons.dashboard_outlined, tr('لوحة المالك'), () => tr('شهرك وموظفوك ومخزونك'), _locked, locked: true),
              if (ownerTools && hasBranches && open(Features.branches))
                _Row(Icons.storefront_outlined, tr('الأفرع'), () => tr('إضافة فرع وتسميته وموظفوه'), () => _push(const BranchesPage()))
              else if (ownerTools && saudi)
                _Row(Icons.storefront_outlined, tr('الأفرع'), () => tr('إضافة فرع وتسميته وموظفوه'), _locked, locked: true),
              if (branches != null && branches.canTransfer)
                _Row(Icons.swap_horiz, tr('نقل بضاعة'), () => branches.incoming.isEmpty ? tr('بين الأفرع') : tr('بانتظار الاستلام: {0}', [branches.incoming.length]), () => _push(const TransferPage())),
              _Row(Icons.inventory_2_outlined, tr('المخزون'), stockSub, tool(const StockPage()), locked: !toolsOpen),
              if (ref.watch(piecesRepoProvider) != null)
                _Row(Icons.diamond_outlined, tr('المعروضات'), () => tr('القطع المتوفرة: {0}', [fCount(ref.watch(availablePiecesProvider).value?.length ?? 0)]), () => _push(const PiecesPage()))
              else if (saudi)
                _Row(Icons.diamond_outlined, tr('المعروضات'), () => tr('قطعك المعروضة بصورها وأوزانها'), _locked, locked: true),
              _Row(Icons.receipt_long_outlined, tx('المصاريف', 'المصروفات'), () => tx('هذا الشهر: ${LocalCur.money(monthExpenseTotal(monthExp, today.substring(0, 7)))}', tr('هذا الشهر: {0}', [LocalCur.money(monthExpenseTotal(monthExp, today.substring(0, 7)))])), tool(const ExpensesPage(), open: expensesOpen), locked: !expensesOpen),
              _Row(Icons.payments_outlined, tr('إغلاق الصندوق اليومي'), () => tr('مبيعات اليوم: {0}', [LocalCur.money(sales.where((s) => s.date == today && s.counts).fold<double>(0, (a, s) => a + s.receivedUsd))]), tool(const CashClosePage(), open: cashOpen), locked: !cashOpen),
              if (!saudi && ownerTools && daySummary)
                _Row(Icons.nightlight_outlined, tr('رسالة نهاية اليوم'), () => summaryPrefs == null ? '—' : (summaryPrefs.enabled ? tr('كل يوم {0}', [dayHour(summaryPrefs.hour)]) : tr('متوقفة')), () => _push(const DaySummaryPage())),
              // Turned off by the developer (the hub): gone from the list in
              // the Saudi base app, no lock (owner, 2026-12-30). «حاسبة الزكاة»
              // is open in every plan (features.always_open, v172), so closed
              // here means the hub's switch alone. Dar Dahab: as before.
              if (!saudi || zakatOpen)
                _Row(Icons.calculate_outlined, tr('حاسبة زكاة الذهب'), () => tx('النصاب والحول وموعد الزكاة', 'الحد الأدنى والحول وموعد الزكاة'), tool(const ZakatPage(), open: zakatOpen), locked: !zakatOpen),
            ]),
            // The rest of the tools, apart from the daily ones (his word, 2026-12-27).
            if (ownerTools && saudi)
              _Group('extra', tr('أدوات إضافية'), [
                _Row(Icons.query_stats_rounded, tr('دراسة الجدوى'), () => tr('كم تبيع لتغطي مصروفاتك'), tool(const StudyPage(), open: expensesOpen), locked: !expensesOpen),
                _Row(Icons.nightlight_outlined, tr('ملخص اليوم'), () => !daySummary ? tr('رسالة بأرقام يومك كل مساء') : summaryPrefs == null ? '—' : (summaryPrefs.enabled ? tr('كل يوم {0}', [dayHour(summaryPrefs.hour)]) : tr('متوقفة')), daySummary ? () => _push(const DaySummaryPage()) : _locked, locked: !daySummary),
                more(Features.wealth, Icons.balance_rounded, wealthName, wealthSub(), const WealthPage()),
                more(Features.shield, Icons.shield_moon_outlined, shieldName, tr('الذهب الذي تحتاج شراءه بدل ما بعته'), const ShieldPage()),
                more(Features.expertEye, Icons.visibility_outlined, expertName, tr('رأس المال المتوقف في الواجهة'), const ExpertPage()),
                more(Features.opportunity, Icons.gps_fixed_rounded, opportunityName, tr('تنبيه عند السعر الذي تنتظره'), const OpportunityPage()),
                more(Features.vip, Icons.event_outlined, occasionsName, tr('أعياد عملائك ومناسباتك القادمة'), const VipPage()),
                more(Features.showcase, Icons.tv_rounded, tr('المعرض الحي'), tr('قطعك على شاشة المحل'), const ShowcasePage()),
                more(Features.album, Icons.photo_album_outlined, tr('الألبوم الخاص'), tr('رابط بقطع تختارها لعميلك'), const AlbumPage()),
                more(Features.seasons, Icons.explore_outlined, seasonsName, tr('رمضان والأعياد ومواسمك الخاصة'), const SeasonsPage()),
              ]),
            _Group('team', tr('الأمان والفريق'), [
              _Row(Icons.shield_outlined, tr('الأمان'), lockSub, () => _push(const SecurityPage())),
              _Row(Icons.group_outlined, tr('الموظفون'), () => tr('{0} موظفين', [fCount(members.length)]), () => _push(const EmployeesPage())),
              if (isOwner && (devices?.enabled ?? false))
                _Row(Icons.devices_rounded, tr('الأجهزة'), () => tr('الموافقة على الأجهزة وقفلها'), () => _push(const DevicesPage()), badge: devices!.waiting.isEmpty ? null : tr('{0} بانتظار الموافقة', [fCount(devices.waiting.length)])),
              if (role?.canSeeActivity ?? false)
                _Row(Icons.format_list_bulleted, tr('سجل النشاط'), () => lastLog == null ? '—' : tr('آخر نشاط: {0} · {1}', [hmOf(lastLog.at), lastLog.who]), tool(const ActivityPage()), locked: !toolsOpen),
              // Not in the Saudi app: the developer never sees the numbers.
              if (isOwner && !saudi)
                _Row(
                  Icons.support_agent_outlined,
                  tr('الدعم الفني'),
                  () => tr('السماح للدعم الفني بالاطلاع على الأرقام'),
                  () => _toggleSupport(supportVisible),
                  trailing: _EyeToggle(on: supportVisible),
                  chevron: false,
                ),
              if (isOwner && ref.watch(supportChatProvider) != null)
                _Row(
                  Icons.chat_bubble_outline,
                  tx('راسل الدعم', 'مراسلة الدعم'),
                  () => accepted ? supportAcceptedText : tx('رسالة مباشرة للمطوّر', 'رسالة مباشرة إلى المطوّر'),
                  () => _push(const SupportChatPage()),
                  badge: accepted ? tr('مقبول') : null,
                ),
            ]),
            _Group('app', tr('التطبيق'), [
              // The Saudi base app: the currency also picks the market (§74).
              if (saudi) _Row(Icons.payments_outlined, tr('العملة'), () => DispCur.cur.labelAr, _pickCurrency),
              // This phone's own look; the dark one spreads from the switch.
              if (saudi)
                _Row(
                  dark ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
                  tr('الثيم'),
                  () => dark ? tr('داكن') : tr('فاتح'),
                  _flipTheme,
                  trailing: ThemeSwitch(key: _themeSwitch, dark: dark, onChanged: (_) => _flipTheme()),
                  chevron: false,
                ),
              // Opened in a browser tab (never the installed app nor the APK / EXE).
              if (saudi && InstallButtons.visible)
                _Row(Icons.install_mobile_rounded, tr('ثبّت التطبيق'), () => InstallButtons.subtitle(InstallButtons.way), () => InstallButtons.start(context)),
              _Row(Icons.sell_outlined, tx('الأسعار ومصدرها', 'الأسعار'), () => autoPrices ? pmaLine ?? tx('الذهب: الليرة اليوم · الصرف: الليرة الآن', 'تحديث تلقائي') : tr('إدخال يدوي'), () => _push(const PricesPage())),
              if (canStorage)
                _Row(
                  Icons.storage_rounded,
                  tx('مساحة السيرفر', 'مساحة الخادم'),
                  () => storage == null ? tr('نسخة احتياطية وتنظيف') : tx('\u2066${storage.pct.toStringAsFixed(1)}%\u2069 مستعملة', tr('\u2066{0}%\u2069 مستخدمة', [storage.pct.toStringAsFixed(1)])),
                  () => _push(const StoragePage()),
                  badge: storage == null || storage.level == StorageLevel.ok ? null : tx('قربت تمتلي', 'أوشكت على الامتلاء'),
                ),
              if (user?.isDeveloper ?? false)
                _Row(Icons.admin_panel_settings_outlined, tr('لوحة المطوّر'), () => tx('الترخيص والموظفين وسجل الدخول', 'الترخيص والموظفون وسجل الدخول'), () => _push(const AdminScreen())),
              _Row(Icons.info_outline, tr('حول التطبيق'), () => tx('v$version · الزبون #${shop.customerNo}', tr('v{0} · العميل #{1}', [version, shop.customerNo])), () => _push(const AboutPage())),
            ]),
          ];

          final shopCard = ShopCard(
            child: Row(
              children: [
                Container(
                  width: 64,
                  height: 64,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(color: c.dark ? c.bg : c.value, borderRadius: BorderRadius.circular(16)),
                  child: Image.asset(shop.logoAsset, fit: BoxFit.contain, errorBuilder: (_, _, _) => const SizedBox()),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // A trial copy: its days left beside the name (Saudi base).
                      Row(
                        children: [
                          Flexible(child: Text(shop.nameAr, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17, color: c.value))),
                          const SizedBox(width: 8),
                          const TrialChip(),
                        ],
                      ),
                      Text(user == null ? '—' : '${user.displayName} · ${user.email}', key: const ValueKey('setWho'), textDirection: TextDirection.ltr, textAlign: startSide, style: TextStyle(fontSize: 13, color: c.label)),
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
            if (!canSee) ...[
              ShopCard(
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text(tx('الإعدادات متاحة لحساب المدير فقط.\nصلاحيتك: ${role?.labelAr ?? '—'}', tr('الإعدادات متاحة لحساب المدير فقط.\nصلاحيتك: {0}', [role?.labelAr ?? '—'])), key: const ValueKey('noSettings'), textAlign: TextAlign.center, style: TextStyle(color: c.label)),
                ),
              ),
            ] else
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
            PillButton(tr('تسجيل الخروج'), kind: BtnKind.danger, block: true, onPressed: _logout),
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text('${shop.nameAr} · v$version', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: c.label)),
            ),
          ];
          final title = Padding(padding: const EdgeInsets.only(bottom: 14), child: Text(tr('الإعدادات'), style: Theme.of(context).textTheme.headlineLarge));
          ref.watch(landscapeProvider);
          if (canSee && isPhoneLandscape(context)) {
            return LandPanes(
              start: [
                title,
                shopCard,
                for (final g in groups) _GroupPick(key: ValueKey('groupPick_${g.id}'), group: g, selected: g.id == _pane, onTap: () => setState(() => _pane = g.id)),
                const SizedBox(height: 4),
                ...accountAndOut,
              ],
              end: [ListCard(children: _groupRows(groups.firstWhere((g) => g.id == _pane, orElse: () => groups.first)))],
            );
          }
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
  const _Row(this.icon, this.title, this.sub, this.onTap, {this.badge, this.trailing, this.chevron = true, this.locked = false});
  final IconData icon;
  final String title;
  final String Function() sub;
  final VoidCallback onTap;
  final String? badge;
  final Widget? trailing;
  final bool chevron;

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
      label: on ? tr('الأرقام ظاهرة للدعم الفني') : tr('الأرقام مخفية عن الدعم الفني'),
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

List<Widget> _groupRows(_Group group) => [
  for (final r in group.rows)
    ListRow(
      key: ValueKey('row_${r.title}'),
      leading: LockBadge(locked: r.locked, child: IconBox(r.icon)),
      title: r.title,
      subtitle: r.sub(),
      trailing: r.trailing ?? (r.badge == null ? null : TagPill(r.badge!, kind: TagKind.paid)),
      chevron: r.chevron,
      onTap: r.onTap,
    ),
];

/// A group's pill while its rows show beside it (phone held sideways).
class _GroupPick extends StatelessWidget {
  const _GroupPick({super.key, required this.group, required this.selected, required this.onTap});
  final _Group group;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          height: 52,
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: selected ? c.value : c.card,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: selected ? c.value : c.line, width: .5),
          ),
          child: Row(
            children: [
              Expanded(child: Text(group.title, style: TextStyle(fontFamily: AppFonts.heading, fontSize: 16, fontWeight: FontWeight.w700, color: selected ? c.card : c.value))),
              Text('${group.rows.length}', style: TextStyle(fontSize: 12, color: selected ? c.card : c.label)),
              const SizedBox(width: 10),
              Icon(Icons.chevron_right, size: 20, color: selected ? c.card : c.label),
            ],
          ),
        ),
      ),
    );
  }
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
                    children: _groupRows(group),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}
