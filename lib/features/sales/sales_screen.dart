/// الرئيسية tab: header, sticky month-net bar, prices card, بيع / شراء.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/exchange/exchange_view.dart';
import 'package:gold_shop_app/features/purchases/purchases_view.dart';
import 'package:material_ui/material_ui.dart';

import 'sales_providers.dart';
import 'widgets/home_header.dart';
import 'widgets/prices_card.dart';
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
    const h = EdgeInsets.symmetric(horizontal: 16);
    return ColoredBox(
      color: c.bg,
      child: SafeArea(
        bottom: false,
        child: CustomScrollView(
          controller: _scroll,
          slivers: [
            const SliverPadding(padding: h, sliver: SliverToBoxAdapter(child: HomeHeader())),
            if (!showBuy && !showEx) const SliverPersistentHeader(pinned: true, delegate: _BarDelegate()),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
              sliver: SliverToBoxAdapter(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SiteWarnBanner(),
                        const PricesCard(),
                        SegControl<MainSegment>(
                          semanticsLabel: 'القسم',
                          options: [
                            (MainSegment.sale, 'بيع'),
                            if (canBuy) (MainSegment.buy, 'شراء'),
                            if (canBuy) (MainSegment.exchange, 'تبديل'),
                          ],
                          selected: showBuy ? MainSegment.buy : (showEx ? MainSegment.exchange : MainSegment.sale),
                          onChanged: ref.read(mainSegmentProvider.notifier).set,
                        ),
                        if (showBuy)
                          PurchasesView(formKey: _buyFormKey)
                        else if (showEx)
                          const ExchangeView()
                        else
                          SalesView(scrollToTop: _toTop, formKey: _saleFormKey),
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
}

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
