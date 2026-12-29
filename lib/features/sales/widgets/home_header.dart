/// Header of the main tab (account chip, free-version badge, shimmering
/// gold logo, sub-title) and the sticky month-net bar.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/theme/seasonal/seasonal_providers.dart';
import 'package:gold_shop_app/core/widgets/gold_logo.dart';
import 'package:gold_shop_app/core/widgets/header_chips.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/settings/pages/free_version_page.dart';
import 'package:gold_shop_app/features/settings/widgets/update_sheet.dart';
import 'package:gold_shop_app/features/settings/widgets/whats_new_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../sales_providers.dart';
import 'period_chips.dart';
import 'ui.dart';


class HomeHeader extends ConsumerWidget {
  const HomeHeader({super.key, this.compact = false});

  /// Desktop: only the account chip and badge row (the logo sits in the side
  /// panel).
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final shop = ref.watch(shopConfigProvider);
    final chips = _chips(context, themed: ref.watch(activeSeasonalThemeProvider) != null);
    if (compact) {
      return Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 12),
        child: SizedBox(height: 32, child: chips),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 10),
      child: Column(
        children: [
          SizedBox(height: 32, child: chips),
          const SizedBox(height: 2),
          LayoutBuilder(
            builder: (_, k) => GoldLogo(
              width: (k.maxWidth * .66).clamp(0, 240).toDouble(),
              maskAsset: shop.logoMaskAsset,
              semanticLabel: shop.nameAr,
            ),
          ),
          Text(tr(shop.taglineAr), style: TextStyle(fontSize: 13, color: c.label)),
        ],
      ),
    );
  }
}

/// The header and the month-net bar in one line (phone held sideways).
class LandHomeBar extends ConsumerWidget {
  const LandHomeBar({super.key, required this.showNet});
  final bool showNet;

  static const height = 52.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final shop = ref.watch(shopConfigProvider);
    return Container(
      height: height,
      decoration: BoxDecoration(color: c.soft, border: Border(bottom: BorderSide(color: c.line, width: .5))),
      child: Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 12, 0),
              child: Row(
                children: [
                  Expanded(child: SizedBox(height: 32, child: _chips(context, themed: ref.watch(activeSeasonalThemeProvider) != null))),
                  GoldLogo(width: 62, maskAsset: shop.logoMaskAsset, semanticLabel: shop.nameAr),
                ],
              ),
            ),
          ),
          Expanded(child: showNet ? const MonthNetBar(plain: true) : const SizedBox()),
        ],
      ),
    );
  }
}

/// Account chip on the reading-start side, free-version badge at the end
/// (the «تحديث جديد» chip before it while an update waits, and the round
/// «شو الجديد» chip before that while a release video waits).
/// While a seasonal theme is on, the «ثلج» switch sits before the badge and
/// the account chip takes the room left (so nothing overflows on phones).
/// The Saudi base app has no free-version badge (his word, 2026-12-28): a
/// trial shop sees its days left in «الإعدادات» instead ([TrialChip]).
Widget _chips(BuildContext context, {required bool themed}) => Row(
  children: themed
      ? [
          const Expanded(child: Align(alignment: AlignmentDirectional.centerStart, child: _AccountAndPeriod())),
          const WhatsNewChip(),
          const UpdateChip(),
          const SnowToggle(),
          if (!HomeShop.saudi) FreeBadge(onTap: () => _openFreeVersion(context)),
        ]
      : [
          // Expanded + Align (not Flexible + Spacer): the chips after it stay
          // at the end of the row on wide screens too.
          const Expanded(child: Align(alignment: AlignmentDirectional.centerStart, child: _AccountAndPeriod())),
          const WhatsNewChip(),
          const UpdateChip(),
          if (!HomeShop.saudi) FreeBadge(onTap: () => _openFreeVersion(context)),
        ],
);

/// The account chip, then the date and its net (Saudi app, «بيع»). The
/// date and net keep their size while the row has room; the account chip
/// gives way first (down to [_accountMin]), then the date and net shrink
/// together rather than run out of the row.
class _AccountAndPeriod extends ConsumerWidget {
  const _AccountAndPeriod();

  static const _accountMin = 96.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(periodChipsShownProvider)) return const AccountChip();
    return CustomMultiChildLayout(
      delegate: _StartRow(Directionality.of(context), _accountMin),
      children: [
        LayoutId(id: #period, child: const FittedBox(fit: BoxFit.scaleDown, child: PeriodChips())),
        LayoutId(id: #account, child: const AccountChip()),
      ],
    );
  }
}

class _StartRow extends MultiChildLayoutDelegate {
  _StartRow(this.dir, this.accountMin);
  final TextDirection dir;
  final double accountMin;

  @override
  void performLayout(Size size) {
    final h = BoxConstraints(maxHeight: size.height);
    final period = layoutChild(#period, h.copyWith(maxWidth: (size.width - accountMin).clamp(0, size.width)));
    final account = layoutChild(#account, h.copyWith(maxWidth: size.width - period.width));
    final rtl = dir == TextDirection.rtl;
    double y(Size s) => (size.height - s.height) / 2;
    positionChild(#account, Offset(rtl ? size.width - account.width : 0, y(account)));
    positionChild(#period, Offset(rtl ? size.width - account.width - period.width : account.width, y(period)));
  }

  @override
  bool shouldRelayout(_StartRow old) => old.dir != dir || old.accountMin != accountMin;
}

/// The free-version chip opens «النسخة المجانية» directly (not Settings).
void _openFreeVersion(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const FreeVersionPage()));

/// Sticky «صافي MM/YYYY (غ)» bar with month arrows.
class MonthNetBar extends ConsumerWidget {
  const MonthNetBar({super.key, this.plain = false});

  /// Inside [LandHomeBar]: no background of its own.
  final bool plain;

  static const height = 53.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final ym = ref.watch(selDateProvider.select((d) => d.substring(0, 7)));
    final cur = ref.watch(todayProvider.select((d) => d.substring(0, 7)));
    final t = ref.watch(monthNetProvider);
    final p = ym.split('-');
    final sel = ref.read(selDateProvider.notifier);
    return Semantics(
      container: true,
      label: tr('صافي الشهر'),
      child: Container(
        height: height,
        padding: plain ? const EdgeInsetsDirectional.fromSTEB(4, 0, 11, 0) : const EdgeInsets.symmetric(horizontal: 12),
        decoration: plain ? null : BoxDecoration(
          color: c.soft,
          border: Border.symmetric(horizontal: BorderSide(color: c.line, width: .5)),
        ),
        child: Row(
          children: [
            NavArrow(glyph: '›', label: tr('الشهر السابق'), onTap: () => sel.shiftMonth(-1)),
            const SizedBox(width: 4),
            Expanded(
              child: Tooltip(
                message: tx('${ym == cur ? 'التراكمي حتى اليوم · ' : 'الشهر كامل · '}${fCount(t.count)} عملية · الصافي بالغرام', tr('{0}{1} عملية · الصافي بالجرام', [ym == cur ? tr('التراكمي حتى اليوم · ') : tr('الشهر كامل · '), fCount(t.count)])),
                child: Text(
                  tx('صافي ${p[1]}/${p[0]} (غ)', tr('صافي {0}/{1} (جم)', [p[1], p[0]])),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: c.label),
                ),
              ),
            ),
            NetText(t.net, size: 20, suffix: ''),
            const SizedBox(width: 4),
            NavArrow(
              glyph: '‹',
              label: tr('الشهر التالي'),
              enabled: ym.compareTo(cur) < 0,
              onTap: () => sel.shiftMonth(1),
            ),
          ],
        ),
      ),
    );
  }
}
