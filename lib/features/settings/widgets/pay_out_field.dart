import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/sales/widgets/ui.dart' show AppInput, Field, SelectBox, jsNum;
import 'package:material_ui/material_ui.dart';

import '../domain/cash_logic.dart';

/// «طريقة الدفع» of a purchase or an expense: which drawer the money leaves.
class PayOutController {
  PayOutController(WidgetRef ref, [PaidBy? initial]) {
    final p = initial ?? cashDrawer;
    key = bucketKeyOf(p.method, p.currency);
    final rate = p.currency == Currency.syp ? p.rate : ref.read(pricesStateProvider).value?.fx?.sell;
    this.rate = TextEditingController(text: rate == null ? '' : jsNum(rate));
  }

  late String key;

  /// New lira per dollar; used by the lira drawer only.
  late final TextEditingController rate;

  CashBucket get bucket => payOutBuckets.firstWhere((b) => b.key == key, orElse: () => payOutBuckets.first);

  /// Null while the lira rate is missing.
  PaidBy? get value {
    final b = bucket;
    if (!b.isSyp) return PaidBy(b.method, b.currency, b.currency == Currency.usd ? null : cashDrawer.rate);
    final r = parseNum(rate.text);
    return r > 0 ? PaidBy(b.method, b.currency, r) : null;
  }

  void dispose() => rate.dispose();
}

class PayOutField extends StatelessWidget {
  const PayOutField({super.key, required this.controller, required this.onChanged});
  final PayOutController controller;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final b = controller.bucket;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Field(
          label: tr('طريقة الدفع'),
          child: SelectBox<String>(
            key: const ValueKey('payOut'),
            value: b.key,
            items: [for (final x in payOutBuckets) (x.key, x.label)],
            onChanged: (k) {
              controller.key = k;
              onChanged();
            },
            semanticsLabel: tr('طريقة الدفع'),
          ),
        ),
        if (b.isSyp)
          Field(
            label: tr('سعر السوق (ل.س جديدة / \$)'),
            child: AppInput(key: const ValueKey('payOutRate'), controller: controller.rate, numeric: true, semanticsLabel: tr('سعر السوق ليرة جديدة لكل دولار')),
          ),
      ],
    );
  }
}
