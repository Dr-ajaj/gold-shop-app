/// The karat field of every form, and which karats the shop sells (v204, set
/// from the hub).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/sales/widgets/ui.dart';
import 'package:material_ui/material_ui.dart';

/// Lowest first: the five the app always had, then what the hub added.
/// [also] is a karat already saved on the record.
List<int> karatChoices(Set<int>? enabled, [int? also]) => karatsWith([...?enabled, ?also])..sort();

/// Karats nothing new is sold in; none while the server has not said.
Set<int> lockedKarats(Set<int>? enabled) => enabled == null ? {} : {...karats}.difference(enabled);

/// [k], or the first enabled one when [k] is locked: what a new form starts on.
int startKarat(Set<int>? enabled, int k) =>
    enabled == null || enabled.contains(k) ? k : const [21, 18, 24, 22, 14].firstWhere(enabled.contains, orElse: () => enabled.first);

/// [selling] locks the karats the shop does not sell; buying takes any.
class KaratBox extends ConsumerWidget {
  const KaratBox({super.key, required this.value, required this.onChanged, this.selling = true, this.semanticsLabel});
  final int value;
  final ValueChanged<int> onChanged;
  final bool selling;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(karatsEnabledProvider);
    return SelectBox<int>(
      value: value,
      numeric: true,
      items: [for (final k in karatChoices(enabled, value)) (k, '$k')],
      locked: selling ? (lockedKarats(enabled)..remove(value)) : const {},
      onLocked: (_) => showToast(context, karatLockedMessage),
      onChanged: onChanged,
      semanticsLabel: semanticsLabel ?? tr('العيار'),
    );
  }
}
