import 'package:gold_shop_app/core/layout/direction.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_core/gold_core.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/lira_text.dart';
import 'package:gold_shop_app/data/providers.dart';

/// Numbers are always laid out left-to-right in Montserrat (`.num`), even
/// inside the RTL UI; aligned to the end (right) by default.
class NumText extends StatelessWidget {
  const NumText(
    this.text, {
    super.key,
    this.size = 18,
    this.weight = FontWeight.w700,
    this.color,
    this.align,
    this.unit,
    this.semanticsLabel,
  });

  final String text;
  final double size;
  final FontWeight weight;
  final Color? color;
  final TextAlign? align;

  /// Small label-coloured suffix, e.g. `غ` or `$`.
  final String? unit;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final style = numberStyle(c, size: size, weight: weight).copyWith(color: color ?? c.value);
    // Saudi base: «ل.س» small on the left of the number (owner, 2026-12-30).
    final liraUnit = liraLeftOn && unit != null && unit!.startsWith(tr('ل.س'));
    final liraSpans = liraLeftOn && unit == null ? liraLeftSpans(text, size: size, symColor: c.label) : null;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Text.rich(
        liraUnit
            ? TextSpan(
                children: [
                  TextSpan(text: liraSymIsolated(unit!), style: TextStyle(fontSize: size * liraSymFactor, fontWeight: FontWeight.w500, color: c.label, fontFamily: AppFonts.body)),
                  TextSpan(text: ' $text'),
                ],
              )
            : liraSpans != null
            ? TextSpan(children: liraSpans)
            : TextSpan(
          text: text,
          children: [
            if (unit != null)
              TextSpan(
                text: ' $unit',
                style: TextStyle(fontSize: size * .62, fontWeight: FontWeight.w500, color: c.label, fontFamily: AppFonts.body),
              ),
          ],
        ),
        style: style,
        textAlign: align ?? startSide,
        semanticsLabel: semanticsLabel,
        maxLines: 1,
        overflow: TextOverflow.fade,
        softWrap: false,
      ),
    );
  }
}

/// Arabic reading of a weight («أربعة غرامات وواحد وثلاثون سانتي»), `.rd`.
class WeightReading extends StatelessWidget {
  const WeightReading(this.grams, {super.key, this.prefix = '', this.size = 13, this.color});
  final num? grams;

  /// e.g. `القراءة: `.
  final String prefix;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final g = grams;
    if (g == null || !g.isFinite || g <= 0) return const SizedBox.shrink();
    return Text(
      '$prefix${weightWords(g.abs())}',
      style: TextStyle(fontSize: size, color: color ?? context.shop.text, height: 1.4),
    );
  }
}

/// Weight `5.20 غ` + its reading underneath.
class WeightWithReading extends StatelessWidget {
  const WeightWithReading(this.grams, {super.key, this.size = 18});
  final double grams;
  final double size;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [NumText(fw(grams), size: size, unit: tx('غ', 'جم')), WeightReading(grams)],
  );
}

/// A new-SYP amount, e.g. `15,475 ل.س` (the shop setting is always the new lira).
class LiraAmount extends ConsumerWidget {
  const LiraAmount(this.newLira, {super.key, this.mode, this.size = 18, this.align = CrossAxisAlignment.end});

  final num newLira;

  /// Overrides the setting.
  final LiraMode? mode;
  final double size;
  final CrossAxisAlignment align;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = mode ?? ref.watch(shopSettingsProvider).value?.liraMode ?? LiraMode.newLira;
    final c = context.shop;
    final newLine = NumText(fmtL(newLira), size: size, unit: tr('ل.س'));
    final oldLine = NumText(fmtOldL(newLira), size: m == LiraMode.oldLira ? size : size * .7, weight: m == LiraMode.oldLira ? FontWeight.w700 : FontWeight.w500, color: m == LiraMode.oldLira ? null : c.label, unit: tr('قديمة'));
    return Semantics(
      label: liraText(newLira, m),
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: align,
        mainAxisSize: MainAxisSize.min,
        children: switch (m) {
          LiraMode.newLira => [newLine],
          LiraMode.oldLira => [oldLine],
          LiraMode.both => [newLine, oldLine],
        },
      ),
    );
  }
}

/// `.stat` tile: small label, big LTR number, optional reading line.
class StatCard extends StatelessWidget {
  const StatCard({super.key, required this.label, required this.value, this.unit, this.reading, this.valueColor, this.child, this.onTap});

  final String label;
  final String value;
  final String? unit;

  /// Line under the value (e.g. a [weightWords] reading).
  final String? reading;
  final Color? valueColor;

  /// Replaces the value line when given (e.g. a [LiraAmount]).
  final Widget? child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final body = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.line, width: .5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: c.label)),
          child ?? NumText(value, size: 18, unit: unit, color: NumMask.on ? null : valueColor),
          if (reading != null && reading!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(reading!, style: TextStyle(fontSize: 13, color: c.text)),
            ),
        ],
      ),
    );
    return Semantics(
      container: true,
      label: '$label: $value${unit != null ? ' $unit' : ''}',
      child: onTap == null ? body : GestureDetector(onTap: onTap, child: body),
    );
  }
}

/// Two-column grid of [StatCard]s (`.stats`); [wide] indexes span both columns.
class StatGrid extends StatelessWidget {
  const StatGrid({super.key, required this.children, this.wide = const {}, this.gap = 10});
  final List<Widget> children;
  final Set<int> wide;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    var i = 0;
    while (i < children.length) {
      if (wide.contains(i) || i == children.length - 1) {
        rows.add(children[i]);
        i++;
      } else if (wide.contains(i + 1)) {
        rows.add(children[i]);
        i++;
      } else {
        rows.add(
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [Expanded(child: children[i]), SizedBox(width: gap), Expanded(child: children[i + 1])],
            ),
          ),
        );
        i += 2;
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var j = 0; j < rows.length; j++) ...[if (j > 0) SizedBox(height: gap), rows[j]],
      ],
    );
  }
}
