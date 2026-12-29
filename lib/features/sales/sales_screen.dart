/// الرئيسية tab: header, sticky month-net bar, prices card, بيع / شراء.
library;

import 'package:gold_shop_app/features/branches/branch_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/layout/adaptive.dart';
import 'package:gold_shop_app/core/layout/finger_pager.dart';
import 'package:gold_shop_app/core/layout/landscape.dart';
import 'package:gold_shop_app/core/layout/desktop_form_dialog.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/exchange/exchange_view.dart';
import 'package:gold_shop_app/features/purchases/purchases_providers.dart';
import 'package:gold_shop_app/features/purchases/purchases_view.dart';
import 'package:gold_shop_app/features/tools/price_alert_strip.dart';
import 'package:gold_shop_app/data/showcase.dart';
import 'package:material_ui/material_ui.dart';

import 'sales_providers.dart';
import 'widgets/home_header.dart';
import 'widgets/period_chips.dart' show monthBarHiddenProvider;
import 'widgets/prices_card.dart';
import 'widgets/sale_form.dart';
import 'widgets/sales_view.dart';
import 'widgets/ui.dart';

class SalesScreen extends ConsumerStatefulWidget {
  const SalesScreen({super.key});
  @override
  ConsumerState<SalesScreen> createState() => _SalesScreenState();
}

class _SalesScreenState extends ConsumerState<SalesScreen> {
  final _scroll = ScrollController();
  final _saleFormKey = GlobalKey();
  final _buyFormKey = GlobalKey();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _toTop() => _scroll.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final seg = ref.watch(mainSegmentProvider);
    final canBuy = ref.watch(currentRoleProvider.select((r) => r?.canManagePurchases ?? false));
    final showBuy = canBuy && seg == MainSegment.buy;
    final showEx = canBuy && seg == MainSegment.exchange;
    if (isDesktopLayout(context)) return _desktop(context, canBuy: canBuy, showBuy: showBuy, showEx: showEx);
    ref.watch(landscapeProvider);
    if (isPhoneLandscape(context)) return _landscape(context, canBuy: canBuy, showBuy: showBuy, showEx: showEx);
    const h = EdgeInsets.symmetric(horizontal: 16);
    // «شهري» (Saudi app): the header carries the month and its net.
    final hideBar = ref.watch(_noMonthBarProvider);
    return ColoredBox(
      color: c.bg,
      child: SafeArea(
        bottom: false,
        child: CustomScrollView(
          controller: _scroll,
          slivers: [
            const SliverPadding(padding: h, sliver: SliverToBoxAdapter(child: HomeHeader())),
            if (!showBuy && !showEx && !hideBar) const SliverPersistentHeader(pinned: true, delegate: _BarDelegate()),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
              sliver: SliverToBoxAdapter(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const BranchPicker(writes: true),
                        const PriceAlertStrip(),
                        const SiteWarnBanner(),
                        const PricesCard(),
                        SegControl<MainSegment>(
                          semanticsLabel: tr('القسم'),
                          options: [
                            (MainSegment.sale, tr('بيع')),
                            if (canBuy) (MainSegment.buy, tr('شراء')),
                            if (canBuy) (MainSegment.exchange, tx('تبديل', 'استبدال')),
                          ],
                          selected: showBuy ? MainSegment.buy : (showEx ? MainSegment.exchange : MainSegment.sale),
                          onChanged: ref.read(mainSegmentProvider.notifier).set,
                        ),
                        FingerPager(
                          key: const ValueKey('mainPager'),
                          tall: true,
                          enabled: ref.watch(saudiModeProvider),
                          gap: 32,
                          index: showBuy ? 1 : (showEx ? 2 : 0),
                          count: canBuy ? 3 : 1,
                          // An open form keeps what is typed: the sections move instead.
                          canDrag: () => ref.read(saleFormProvider) == null && ref.read(purchaseFormProvider) == null,
                          onChanged: (i) => ref.read(mainSegmentProvider.notifier).set(const [MainSegment.sale, MainSegment.buy, MainSegment.exchange][i]),
                          builder: (_, i) => switch (i) {
                            1 => PurchasesView(formKey: _buyFormKey),
                            2 => const ExchangeView(),
                            _ => SalesView(scrollToTop: _toTop, formKey: _saleFormKey),
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Phone held sideways: one slim bar on top, prices and summary beside the
  /// list (or the open form), each side scrolling on its own.
  Widget _landscape(BuildContext context, {required bool canBuy, required bool showBuy, required bool showEx}) => ColoredBox(
    color: context.shop.bg,
    child: SafeArea(
      bottom: false,
      // The keyboard takes half the height: the bar steps aside meanwhile.
      child: LayoutBuilder(builder: (context, k) => Column(
        children: [
          if (k.maxHeight > 280) LandHomeBar(showNet: !showBuy && !showEx && !ref.watch(_noMonthBarProvider)),
          Expanded(
            child: LandPanes(
              endController: _scroll,
              start: [
                const PriceAlertStrip(),
                const SiteWarnBanner(),
                const PricesCard(),
                SegControl<MainSegment>(
                  semanticsLabel: tr('القسم'),
                  options: [
                    (MainSegment.sale, tr('بيع')),
                    if (canBuy) (MainSegment.buy, tr('شراء')),
                    if (canBuy) (MainSegment.exchange, tx('تبديل', 'استبدال')),
                  ],
                  selected: showBuy ? MainSegment.buy : (showEx ? MainSegment.exchange : MainSegment.sale),
                  onChanged: ref.read(mainSegmentProvider.notifier).set,
                ),
                if (!showBuy && !showEx) const SalesSummaryCard(),
                if (showBuy) const PurchaseSummaryCard(),
              ],
              end: [
                const BranchPicker(writes: true),
                if (showBuy)
                  PurchasesView(formKey: _buyFormKey, showSummary: false)
                else if (showEx)
                  const ExchangeView()
                else
                  SalesListPane(scrollToTop: _toTop, formKey: _saleFormKey),
              ],
            ),
          ),
        ],
      )),
    ),
  );

  /// Desktop: prices + summary on the reading-start side, the list (or the
  /// شراء / تبديل view) beside it; each column scrolls on its own. Forms open
  /// as centred dialogs.
  Widget _desktop(BuildContext context, {required bool canBuy, required bool showBuy, required bool showEx}) {
    final c = context.shop;
    final seg = SegControl<MainSegment>(
      semanticsLabel: tr('القسم'),
      options: [
        (MainSegment.sale, tr('بيع')),
        if (canBuy) (MainSegment.buy, tr('شراء')),
        if (canBuy) (MainSegment.exchange, tx('تبديل', 'استبدال')),
      ],
      selected: showBuy ? MainSegment.buy : (showEx ? MainSegment.exchange : MainSegment.sale),
      onChanged: ref.read(mainSegmentProvider.notifier).set,
    );
    // Sample shop: the شراء summary sits where the بيع one does.
    final buySide = showBuy && ref.watch(saudiModeProvider);
    return ColoredBox(
      color: c.bg,
      child: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1240),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(padding: EdgeInsets.symmetric(horizontal: 24), child: HomeHeader(compact: true)),
                if (!showBuy && !showEx && !ref.watch(_noMonthBarProvider)) const MonthNetBar(),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, k) {
                      final side = (k.maxWidth * .4).clamp(320.0, 440.0);
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: side,
                            child: SingleChildScrollView(
                              key: const ValueKey('desktopSideColumn'),
                              padding: const EdgeInsetsDirectional.fromSTEB(24, 16, 10, 28),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const PriceAlertStrip(),
                                  const SiteWarnBanner(),
                                  const PricesCard(),
                                  seg,
                                  if (!showBuy && !showEx) const SalesSummaryCard(),
                                  if (buySide) const PurchaseSummaryCard(),
                                ],
                              ),
                            ),
                          ),
                          Expanded(
                            child: SingleChildScrollView(
                              key: const ValueKey('desktopMainColumn'),
                              controller: _scroll,
                              padding: const EdgeInsetsDirectional.fromSTEB(10, 16, 24, 28),
                              child: showBuy
                                  ? PurchasesView(formKey: _buyFormKey, showSummary: !buySide)
                                  : showEx
                                  ? const ExchangeView()
                                  : SalesListPane(scrollToTop: _toTop, formKey: _saleFormKey),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                DesktopFormDialogHost<SaleFormRequest>(
                  provider: saleFormProvider,
                  onDismiss: (ref) => ref.read(saleFormProvider.notifier).close(),
                  builder: (_, r) => SaleFormCard(key: ObjectKey(r), request: r),
                ),
                DesktopFormDialogHost<PurchaseFormRequest>(
                  provider: purchaseFormProvider,
                  onDismiss: (ref) => ref.read(purchaseFormProvider.notifier).close(),
                  builder: (_, r) => PurchaseFormCard(request: r),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// No month bar: the Saudi base app has none at all (owner, 2026-12-28; the
/// header pill shows the date and its net), and elsewhere «شهري» hides it
/// where the header carries the month ([monthBarHiddenProvider]).
final _noMonthBarProvider = Provider<bool>((ref) => HomeShop.saudi || ref.watch(monthBarHiddenProvider));

class _BarDelegate extends SliverPersistentHeaderDelegate {
  const _BarDelegate();
  @override
  double get maxExtent => MonthNetBar.height;
  @override
  double get minExtent => MonthNetBar.height;
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => const MonthNetBar();
  @override
  bool shouldRebuild(covariant SliverPersistentHeaderDelegate oldDelegate) => false;
}
