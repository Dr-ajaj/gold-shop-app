/// Small building blocks of the main tab, mirroring the prototype's CSS
/// classes (.card .stat .hero .kv .item .badge .btn .seg .field .res …).
///
/// Local to the sales/purchases features: lib/core had no shared versions of
/// these when this was written. Swap for lib/core widgets when they land.
library;

import 'package:gold_shop_app/core/layout/direction.dart';
import 'package:gold_shop_app/core/layout/discard_guard.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:gold_core/gold_core.dart';
import 'package:gold_shop_app/data/models/home_shop.dart' show HomeShop;
import 'package:gold_shop_app/data/showcase.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/layout/adaptive.dart';
import 'package:gold_shop_app/core/layout/close_x.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/lira_text.dart';
import 'package:gold_shop_app/data/providers.dart' show todayProvider;
import 'package:gold_shop_app/features/sales/widgets/day_picker_dialog.dart';
import 'package:gold_shop_app/features/tools/locked_tool.dart' show LockBadge, PressBounce;

/// `.neg` colour of the owner's page.
const negColor = Color(0xFFA32D2D);

/// Montserrat number text, always LTR.
class NumText extends StatelessWidget {
  const NumText(this.text, {super.key, this.size = 18, this.weight = FontWeight.w700, this.color, this.align});
  final String text;
  final double size;
  final FontWeight weight;
  final Color? color;
  final TextAlign? align;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Text(
      text,
      textDirection: TextDirection.ltr,
      textAlign: align,
      style: numberStyle(c, size: size, weight: weight).copyWith(color: color ?? c.value, height: 1.3),
    );
  }
}

/// `.big-net` — grams with the negative colour when below zero.
class NetText extends StatelessWidget {
  NetText(this.value, {super.key, this.size = 30, String? suffix, this.text}) : suffix = suffix ?? tx(' غ', ' جم');
  final double value;
  final double size;
  final String suffix;

  /// Pre-formatted text (defaults to f4(value)).
  final String? text;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: Text(
        '${text ?? f4(value)}$suffix',
        textDirection: TextDirection.ltr,
        style: numberStyle(
          c,
          size: size,
          weight: FontWeight.w500,
        ).copyWith(color: value < 0 && !NumMask.on ? negColor : c.value, height: 1.25), // no sign hint while hidden
      ),
    );
  }
}

/// `.card` with an optional `h2` heading row.
class GCard extends StatelessWidget {
  const GCard({super.key, this.title, this.trailing, required this.child, this.semanticsLabel});
  final String? title;
  final Widget? trailing;
  final Widget child;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Semantics(
      container: true,
      label: semanticsLabel,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.line, width: .5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  children: [
                    Expanded(child: CardTitle(title!)),
                    ?trailing,
                  ],
                ),
              ),
            child,
          ],
        ),
      ),
    );
  }
}

class CardTitle extends StatelessWidget {
  const CardTitle(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      style: TextStyle(
        fontFamily: AppFonts.heading,
        fontSize: 17,
        fontWeight: FontWeight.w700,
        color: context.shop.label,
        height: 1.5,
      ),
    ),
  );
}

/// `.stats` two-column grid; [StatTile.wide] tiles take a full row.
class StatGrid extends StatelessWidget {
  const StatGrid({super.key, required this.tiles});
  final List<StatTile> tiles;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    var i = 0;
    while (i < tiles.length) {
      final t = tiles[i];
      if (t.wide || i + 1 >= tiles.length || tiles[i + 1].wide) {
        rows.add(t);
        i++;
      } else {
        rows.add(
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: t),
                const SizedBox(width: 10),
                Expanded(child: tiles[i + 1]),
              ],
            ),
          ),
        );
        i += 2;
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var r = 0; r < rows.length; r++) ...[if (r > 0) const SizedBox(height: 10), rows[r]],
      ],
    );
  }
}

/// `.stat` (and `.stat.hero` when [hero]).
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    this.label,
    this.value,
    this.child,
    this.wide = false,
    this.hero = false,
    this.valueSize = 15,
  });
  final String? label;
  final String? value;
  final Widget? child;
  final bool wide, hero;
  final double valueSize;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: hero ? c.soft : c.bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: c.line, width: .5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (label != null) Text(label!, style: TextStyle(fontSize: 12, color: c.label, height: 1.5)),
            if (value != null) Align(alignment: AlignmentDirectional.centerEnd, child: NumText(value!, size: valueSize)),
            ?child,
          ],
        ),
      ),
    );
  }
}

/// `.hero` — soft box with a small key and a big value.
class HeroBox extends StatelessWidget {
  const HeroBox({super.key, required this.label, required this.child, this.footer});
  final String label;
  final Widget child;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return MergeSemantics(
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: c.soft, borderRadius: BorderRadius.circular(10)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(label, style: TextStyle(fontSize: 12, color: c.label)),
            child,
            ?footer,
          ],
        ),
      ),
    );
  }
}

/// `.kv` row: label on the right, LTR number on the left.
class Kv extends StatelessWidget {
  const Kv(this.label, this.value, {super.key, this.numeric = true});
  final String label;
  final String value;
  final bool numeric;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text(label, style: TextStyle(fontSize: 14, color: c.label))),
            const SizedBox(width: 8),
            Flexible(
              child: LiraText(
                value,
                textDirection: numeric ? TextDirection.ltr : null,
                textAlign: endSide,
                style: numeric
                    ? numberStyle(c, size: 14, weight: FontWeight.w500)
                    : TextStyle(fontSize: 14, color: c.value, fontWeight: FontWeight.w500),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// `.badge`
class Badge2 extends StatelessWidget {
  const Badge2(this.text, {super.key, this.bg, this.fg});
  final String text;
  final Color? bg, fg;
  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(color: bg ?? c.soft, borderRadius: BorderRadius.circular(20)),
      child: LiraText(text, style: TextStyle(fontSize: 13, color: fg ?? c.value, height: 1.6), symColor: fg),
    );
  }
}

/// `.small` / `.rd` text.
class SmallText extends StatelessWidget {
  const SmallText(this.text, {super.key, this.size = 13, this.color, this.bold = false});
  final String text;
  final double size;
  final Color? color;
  final bool bold;
  @override
  Widget build(BuildContext context) => LiraText(
    text,
    style: TextStyle(
      fontSize: size,
      color: color ?? context.shop.label,
      fontWeight: bold ? FontWeight.w700 : null,
      height: 1.5,
    ),
  );
}

enum BtnKind { primary, ghost, danger, wa }

/// `.btn` — oval, 48 high (40 for `.sm`).
class PillButton extends StatelessWidget {
  const PillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.kind = BtnKind.primary,
    this.small = false,
    this.semanticsLabel,
  });
  final String label;
  final VoidCallback? onPressed;
  final BtnKind kind;
  final bool small;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final (bg, fg, border) = switch (kind) {
      BtnKind.primary => (c.primary, c.onPrimary, c.primary),
      BtnKind.ghost => (c.card, c.value, c.line),
      BtnKind.danger => (c.card, c.danger, c.line),
      BtnKind.wa => (const Color(0xFF2F6B4F), Colors.white, const Color(0xFF2F6B4F)),
    };
    return Semantics(
      label: semanticsLabel,
      button: true,
      excludeSemantics: semanticsLabel != null,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          backgroundColor: bg,
          foregroundColor: fg,
          disabledForegroundColor: fg.withValues(alpha: .5),
          minimumSize: Size(0, small ? 40 : 48),
          padding: EdgeInsets.symmetric(horizontal: small ? 14 : 18),
          shape: StadiumBorder(side: BorderSide(color: border, width: .5)),
          textStyle: TextStyle(fontFamily: AppFonts.body, fontWeight: FontWeight.w700, fontSize: small ? 14 : 16),
        ).copyWith(overlayColor: WidgetStatePropertyAll(c.primaryPress.withValues(alpha: .12))),
        child: Text(label, textAlign: TextAlign.center),
      ),
    );
  }
}

/// `.seg` — oval segmented control.
class SegControl<T> extends StatelessWidget {
  const SegControl({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.small = false,
    this.semanticsLabel,
    this.margin,
    this.locked = const {},
    this.onLockedTap,
  });
  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onChanged;

  /// Options of a tool the shop has not opened: same look, a small tilted
  /// lock in the corner, a press-in on tap and [onLockedTap] instead of
  /// [onChanged].
  final Set<T> locked;
  final ValueChanged<T>? onLockedTap;
  final bool small;
  final EdgeInsets? margin;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Semantics(
      label: semanticsLabel,
      container: true,
      child: Container(
        margin: margin ?? EdgeInsets.only(bottom: small ? 12 : 16),
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: c.soft, borderRadius: BorderRadius.circular(999)),
        // The Saudi base keeps every label on one line, all at one size: when
        // one would wrap, the font of all of them shrinks to fit it.
        child: HomeShop.saudi ? LayoutBuilder(builder: (context, box) => _row(_oneLineSize(context, box.maxWidth))) : _row(null),
      ),
    );
  }

  Widget _row(double? fontSize) => Row(
    children: [
      for (var i = 0; i < options.length; i++) ...[
        if (i > 0) const SizedBox(width: 4),
        Expanded(
          child: locked.contains(options[i].$1)
              ? PressBounce(
                  onTap: () => onLockedTap?.call(options[i].$1),
                  child: _SegButton(label: options[i].$2, selected: false, locked: true, onTap: null, fontSize: fontSize),
                )
              : _SegButton(
                  label: options[i].$2,
                  selected: options[i].$1 == selected,
                  onTap: () => onChanged(options[i].$1),
                  fontSize: fontSize,
                ),
        ),
      ],
    ],
  );

  /// One font size for every label, at most 16 and at least 11, so that the
  /// widest (bold, as when selected) fits its segment on one line.
  double _oneLineSize(BuildContext context, double width) {
    if (!width.isFinite || options.isEmpty) return 16;
    final room = (width - 4.0 * (options.length - 1)) / options.length - 2 * _SegButton.padX;
    if (room <= 0) return 11;
    final base = DefaultTextStyle.of(context).style.merge(const TextStyle(fontSize: 16, fontWeight: FontWeight.w700));
    var widest = 0.0;
    for (final o in options) {
      final tp = TextPainter(text: TextSpan(text: o.$2, style: base), textDirection: Directionality.of(context), textScaler: MediaQuery.textScalerOf(context), maxLines: 1)..layout();
      // A locked option carries its badge beside the label.
      final w = tp.width + (locked.contains(o.$1) ? 14 : 0);
      tp.dispose();
      if (w > widest) widest = w;
    }
    if (widest <= room) return 16;
    return (16 * room / widest).floorToDouble().clamp(11, 16).toDouble();
  }
}

class _SegButton extends StatelessWidget {
  const _SegButton({required this.label, required this.selected, required this.onTap, this.locked = false, this.fontSize});
  final String label;
  final bool selected, locked;
  final VoidCallback? onTap;

  /// Set on the Saudi base ([SegControl] picks one size for all labels): the
  /// label then stays on one line.
  final double? fontSize;

  /// Room kept on each side of a one-line label.
  static const padX = 6.0;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final oneLine = fontSize != null;
    final text = Text(
      label,
      maxLines: oneLine ? 1 : null,
      softWrap: oneLine ? false : null,
      overflow: oneLine ? TextOverflow.visible : null,
      style: TextStyle(
        fontSize: fontSize ?? 16,
        color: selected ? c.value : c.label,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: locked ? tx('$label، مقفل', tr('{0}، غير مفعّل', [label])) : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          constraints: const BoxConstraints(minHeight: 44),
          padding: oneLine ? const EdgeInsets.symmetric(horizontal: padX) : null,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? c.card : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
            border: selected ? Border.all(color: c.line, width: .5) : null,
          ),
          child: locked ? LockBadge(size: 11, child: text) : text,
        ),
      ),
    );
  }
}

/// `.field` label + child.
class Field extends StatelessWidget {
  const Field({super.key, required this.label, required this.child, this.below});
  final String label;
  final Widget child;
  final Widget? below;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(label, style: TextStyle(fontSize: 13, color: context.shop.label)),
        ),
        child,
        ?below,
      ],
    ),
  );
}

/// `.live` — reading line under an input.
class LiveText extends StatelessWidget {
  const LiveText(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 20),
      child: Semantics(
        liveRegion: true,
        child: Text(text, style: TextStyle(fontSize: 13, color: context.shop.value)),
      ),
    ),
  );
}

/// `.err`
class ErrText extends StatelessWidget {
  const ErrText(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 18),
      child: Semantics(
        liveRegion: true,
        child: Text(text, style: TextStyle(fontSize: 13, color: context.shop.danger)),
      ),
    ),
  );
}

/// Two equal columns with a 12 gap (`.row`).
class TwoCols extends StatelessWidget {
  const TwoCols(this.a, this.b, {super.key, this.gap = 12});
  final Widget a, b;
  final double gap;
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: a),
      SizedBox(width: gap),
      Expanded(child: b),
    ],
  );
}

/// Accepts digits (ASCII / Arabic-Indic / Persian) and one decimal mark.
final numInputFormatters = <TextInputFormatter>[FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩۰-۹.,٫،\s-]'))];

/// Text input styled like the page: oval-ish 12 radius, 48 high; numbers LTR.
class AppInput extends StatelessWidget {
  const AppInput({
    super.key,
    required this.controller,
    this.numeric = false,
    this.readOnly = false,
    this.hint,
    this.onChanged,
    this.semanticsLabel,
    this.focusNode,
    this.textColor,
    this.dense = false,
    this.ltr = false,
    this.onSubmitted,
  });
  final TextEditingController controller;

  /// [ltr]: free text that always reads left to right (a code).
  final bool numeric, readOnly, dense, ltr;
  final ValueChanged<String>? onSubmitted;
  final String? hint;
  final ValueChanged<String>? onChanged;
  final String? semanticsLabel;
  final FocusNode? focusNode;
  final Color? textColor;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: c.line, width: .5),
    );
    return Semantics(
      label: semanticsLabel,
      textField: true,
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        readOnly: readOnly,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        textDirection: numeric || ltr ? TextDirection.ltr : null,
        textAlign: numeric || ltr ? startSide : TextAlign.start,
        keyboardType: numeric ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
        inputFormatters: numeric ? numInputFormatters : null,
        // «وضع الخصوصية»: a number field shows ★ for the developer account
        // (the value itself is kept, so saving still works).
        obscureText: numeric && NumMask.on,
        obscuringCharacter: '★',
        autocorrect: false,
        enableSuggestions: !numeric,
        style: numeric
            ? numberStyle(c, size: 16, weight: FontWeight.w400).copyWith(color: textColor ?? (readOnly ? c.value : c.text))
            : TextStyle(fontSize: 16, color: textColor ?? (readOnly ? c.value : c.text)),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: readOnly ? c.soft : c.card,
          hintText: hint,
          hintTextDirection: numeric ? TextDirection.ltr : null,
          hintStyle: TextStyle(color: c.label.withValues(alpha: .6)),
          constraints: BoxConstraints(minHeight: dense ? 44 : 48),
          contentPadding: EdgeInsets.symmetric(horizontal: dense ? 8 : 12, vertical: dense ? 12 : 14),
          border: border,
          enabledBorder: border,
          focusedBorder: border.copyWith(
            borderSide: BorderSide(color: readOnly ? c.line : c.value, width: readOnly ? .5 : 1.5),
          ),
        ),
      ),
    );
  }
}

/// Field-looking button (date / month / select pickers).
class PickerBox extends StatelessWidget {
  const PickerBox({
    super.key,
    required this.text,
    required this.onTap,
    this.numeric = true,
    this.semanticsLabel,
    this.dense = false,
    this.icon = Icons.expand_more_rounded,
  });
  final String text;
  final VoidCallback? onTap;
  final bool numeric, dense;
  final String? semanticsLabel;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Semantics(
      button: true,
      label: semanticsLabel,
      value: text,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          constraints: BoxConstraints(minHeight: dense ? 44 : 48),
          padding: EdgeInsets.symmetric(horizontal: dense ? 8 : 12),
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.line, width: .5),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  text,
                  textDirection: numeric ? TextDirection.ltr : null,
                  textAlign: startSide,
                  overflow: TextOverflow.ellipsis,
                  style: numeric
                      ? numberStyle(c, size: 16, weight: FontWeight.w400).copyWith(color: c.text)
                      : TextStyle(fontSize: 16, color: c.text),
                ),
              ),
              const SizedBox(width: 4),
              Icon(icon, size: 18, color: c.value),
            ],
          ),
        ),
      ),
    );
  }
}

/// `.mnv` — 34×34 month arrow button.
class NavArrow extends StatelessWidget {
  const NavArrow({super.key, required this.glyph, required this.onTap, required this.label, this.enabled = true});
  final String glyph;
  final VoidCallback onTap;
  final String label;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: Opacity(
        opacity: enabled ? 1 : .4,
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            child: Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: c.card,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: c.line, width: .5),
              ),
              child: Text(Directionality.of(context) == TextDirection.rtl ? glyph : (glyph == '›' ? '‹' : '›'), style: TextStyle(fontSize: 20, color: c.value, height: 1)),
            ),
          ),
        ),
      ),
    );
  }
}

/// `.icbtn` — 36 round icon button.
class IconCircleButton extends StatelessWidget {
  const IconCircleButton({super.key, required this.icon, required this.onTap, required this.label, this.child});
  final IconData icon;
  final VoidCallback? onTap;
  final String label;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: 22,
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: c.card,
            border: Border.all(color: c.line, width: .5),
          ),
          alignment: Alignment.center,
          child: child ?? Icon(icon, size: 18, color: c.value),
        ),
      ),
    );
  }
}

/// `.res` — dashed result box.
class ResultBox extends StatelessWidget {
  const ResultBox({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(0, 4, 0, 14),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: ShapeDecoration(
          color: c.bg,
          shape: _DashedBorder(color: c.line, radius: 10),
        ),
        child: child,
      ),
    );
  }
}

class _DashedBorder extends ShapeBorder {
  const _DashedBorder({required this.color, required this.radius});
  final Color color;
  final double radius;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;
  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => getOuterPath(rect);
  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8;
    final path = getOuterPath(rect.deflate(.4));
    for (final m in path.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        canvas.drawPath(m.extractPath(d, d + 4), paint);
        d += 7;
      }
    }
  }

  @override
  ShapeBorder scale(double t) => this;
}

/// Toast as in the page (dark oval, short).
void showToast(BuildContext context, String text) {
  final m = ScaffoldMessenger.maybeOf(context);
  if (m == null) return;
  m
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(text, textAlign: TextAlign.center),
        duration: const Duration(milliseconds: 2200),
        shape: const StadiumBorder(),
      ),
    );
}

/// `askConfirm` — centred dialog with two oval buttons.
Future<bool> askConfirm(
  BuildContext context, {
  required String title,
  required String message,
  String? okText,
  bool danger = false,
}) async {
  final r = await showDialog<bool>(
    context: context,
    barrierColor: const Color(0x612B1F1A),
    builder: (ctx) {
      final c = ctx.shop;
      return Dialog(
        backgroundColor: c.card,
        insetPadding: const EdgeInsets.symmetric(horizontal: 40),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: SizedBox(
          width: 280,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
                child: Column(
                  children: [
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 17, color: c.text, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Text(message, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: c.label)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                child: Row(
                  children: [
                    Expanded(
                      child: PillButton(
                        label: okText ?? tr('تأكيد'),
                        kind: danger ? BtnKind.danger : BtnKind.primary,
                        onPressed: () => Navigator.of(ctx).pop(true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: PillButton(
                        label: tr('إلغاء'),
                        kind: BtnKind.ghost,
                        onPressed: () => Navigator.of(ctx).pop(false),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
  return r ?? false;
}

Widget _closable(BuildContext context, bool x, Widget child) => x ? withCloseX(context, child) : child;

/// Keeps a long title clear of the ✕ of the sample shop.
EdgeInsets _sheetTitlePadding(BuildContext context) => EdgeInsets.fromLTRB(isSaudiMode(context) ? 40 : 0, 0, isSaudiMode(context) ? 40 : 0, 12);

/// Bottom sheet with grab handle and centred title (`.sheet`); a centred
/// dialog with the same title and content on desktop.
Future<T?> showAppSheet<T>(
  BuildContext context, {
  required String title,
  required WidgetBuilder builder,
  // False for short pickers: no ✕ there, a tap outside closes them.
  bool closeButton = true,
}) {
  if (isDesktopLayout(context)) {
    return showDesktopDialog<T>(
      context,
      background: context.shop.card,
      closeButton: closeButton,
      builder: (ctx) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: _sheetTitlePadding(ctx),
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: AppFonts.heading, fontSize: 18, color: ctx.shop.value, fontWeight: FontWeight.w700),
              ),
            ),
            DiscardGuard(child: builder(ctx)),
          ],
        ),
      ),
    );
  }
  return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
    // Sample shop: a drag would skip the «تجاهل التغييرات؟» question.
    enableDrag: !isSaudiMode(context),
      useSafeArea: true,
      backgroundColor: context.shop.card,
      barrierColor: const Color(0x612B1F1A),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        final c = ctx.shop;
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * .9),
          child: _closable(ctx, closeButton, SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 18 + MediaQuery.viewInsetsOf(ctx).bottom),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 5,
                    margin: const EdgeInsets.only(top: 2, bottom: 10),
                    decoration: BoxDecoration(color: c.line, borderRadius: BorderRadius.circular(3)),
                  ),
                ),
                Padding(
                  padding: _sheetTitlePadding(ctx),
                  child: Text(
                    title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: AppFonts.heading,
                      fontSize: 18,
                      color: c.value,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                DiscardGuard(child: builder(ctx)),
              ],
            ),
          )),
        );
      },
    );
}

/// Dual SYP number (`liraNum`): "16,248.75 · 1,624,875 قديمة" with the old
/// part small, or one of them depending on [mode].
class LiraNum extends StatelessWidget {
  const LiraNum(this.amount, {super.key, this.mode = LiraMode.newLira, this.size = 18, this.suffix = ''});
  final double amount;
  final LiraMode mode;
  final double size;
  final String suffix;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final main = numberStyle(c, size: size);
    final old = TextStyle(fontSize: 11, color: c.label.withValues(alpha: .8), fontWeight: FontWeight.w500);
    final spans = switch (mode) {
      LiraMode.oldLira => [TextSpan(text: fmtL(amount * 100), style: main)],
      LiraMode.newLira => [TextSpan(text: fmtL(amount), style: main)],
      LiraMode.both => [
        TextSpan(text: fmtL(amount), style: main),
        TextSpan(text: tr(' · {0} قديمة', [fmtL(amount * 100)]), style: old),
      ],
    };
    return Text.rich(
      TextSpan(children: [...spans, if (suffix.isNotEmpty) TextSpan(text: suffix, style: old)]),
      textAlign: startSide,
    );
  }
}

/// ISO helpers.
String pad2(int n) => n.toString().padLeft(2, '0');
String isoMonth(DateTime d) => '${d.year}-${pad2(d.month)}';
DateTime parseIso(String s) {
  final p = s.split('-').map(int.parse).toList();
  return DateTime(p[0], p.length > 1 ? p[1] : 1, p.length > 2 ? p[2] : 1);
}

/// Shift a `yyyy-mm` by [d] months.
String shiftYm(String ym, int d) {
  final p = ym.split('-').map(int.parse).toList();
  return isoMonth(DateTime(p[0], p[1] - 1 + d, 1));
}

/// Month label of the pickers: «تشرين الثاني 2026».
String monthLabel(String ym) {
  final p = ym.split('-').map(int.parse).toList();
  return '${monthsAr[p[1] - 1]} ${p[0]}';
}

/// `<select>` look-alike: a field box that opens a popup menu.
class SelectBox<T> extends StatelessWidget {
  const SelectBox({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.semanticsLabel,
    this.dense = false,
    this.numeric = false,
    this.fieldLabel,
    this.locked = const {},
    this.onLocked,
  });
  final T value;
  final List<(T, String)> items;

  /// Shown with a small lock; a tap calls [onLocked] instead of [onChanged].
  final Set<T> locked;
  final ValueChanged<T>? onLocked;

  /// Shorter text for the closed box when the menu's text does not fit it.
  final String? fieldLabel;
  final ValueChanged<T> onChanged;
  final String? semanticsLabel;
  final bool dense, numeric;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final label = items.firstWhere((e) => e.$1 == value, orElse: () => items.first).$2;
    return PopupMenuButton<T>(
      tooltip: semanticsLabel ?? '',
      initialValue: value,
      onSelected: (v) => locked.contains(v) ? onLocked?.call(v) : onChanged(v),
      color: c.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: c.line, width: .5),
      ),
      itemBuilder: (_) => [
        for (final it in items)
          PopupMenuItem<T>(
            value: it.$1,
            child: locked.contains(it.$1)
                ? Semantics(
                    label: tr('{0}، غير مفعّل', [it.$2]),
                    excludeSemantics: true,
                    child: Row(
                      children: [
                        Expanded(child: Text(it.$2, style: TextStyle(color: c.label))),
                        Icon(Icons.lock_rounded, key: ValueKey('locked_${it.$1}'), size: 16, color: c.label),
                      ],
                    ),
                  )
                : Text(
                    it.$2,
                    style: TextStyle(
                      color: c.text,
                      fontWeight: it.$1 == value ? FontWeight.w700 : FontWeight.w400,
                    ),
                  ),
          ),
      ],
      child: IgnorePointer(
        child: PickerBox(text: fieldLabel ?? label, onTap: () {}, numeric: numeric, semanticsLabel: semanticsLabel, dense: dense),
      ),
    );
  }
}

/// Day picker → ISO date, or null when cancelled.
///
/// [dayCounts] (`yyyy-mm-dd` → sales count) draws a thin ring on days with
/// sales; [loadMonthCounts] supplies them for other months shown in the dialog.
Future<String?> pickDay(
  BuildContext context,
  String initial, {
  String? last,
  Map<String, int>? dayCounts,
  MonthCountsLoader? loadMonthCounts,
}) async {
  // Never past today unless the caller says so; keep the initial date inside the range
  // (showDatePicker asserts otherwise).
  final first = DateTime(2020);
  final lastDay = parseIso(last ?? ProviderScope.containerOf(context).read(todayProvider));
  var init = parseIso(initial);
  if (init.isAfter(lastDay)) init = lastDay;
  if (init.isBefore(first)) init = first;
  final d = await showDayPicker(
    context: context,
    initialDate: init,
    firstDate: first,
    lastDate: lastDay,
    // «وضع الخصوصية»: no sales rings while the numbers are hidden.
    dayCounts: NumMask.on ? null : dayCounts,
    loadMonthCounts: NumMask.on ? null : loadMonthCounts,
  );
  return d == null ? null : isoDateOf(d);
}

String isoDateOf(DateTime d) => '${d.year}-${pad2(d.month)}-${pad2(d.day)}';

/// Month picker sheet (year arrows + 12 months) → `yyyy-mm`.
Future<String?> pickMonth(BuildContext context, String ym, {String? max}) => showAppSheet<String>(
  context,
  closeButton: false,
  title: tr('اختر الشهر'),
  builder: (ctx) => _MonthPicker(initial: ym, max: max),
);

class _MonthPicker extends StatefulWidget {
  const _MonthPicker({required this.initial, this.max});
  final String initial;
  final String? max;
  @override
  State<_MonthPicker> createState() => _MonthPickerState();
}

class _MonthPickerState extends State<_MonthPicker> {
  late int year = int.parse(widget.initial.substring(0, 4));

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final maxYear = widget.max == null ? 2100 : int.parse(widget.max!.substring(0, 4));
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            NavArrow(glyph: '›', label: tr('السنة السابقة'), onTap: () => setState(() => year--)),
            Expanded(child: Center(child: NumText('$year', size: 18))),
            NavArrow(
              glyph: '‹',
              label: tr('السنة التالية'),
              enabled: year < maxYear,
              onTap: () => setState(() => year++),
            ),
          ],
        ),
        const SizedBox(height: 10),
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 2.6,
          children: [
            for (var m = 1; m <= 12; m++)
              Builder(
                builder: (_) {
                  final ym = '$year-${pad2(m)}';
                  final sel = ym == widget.initial;
                  final ok = widget.max == null || ym.compareTo(widget.max!) <= 0;
                  return Semantics(
                    button: true,
                    selected: sel,
                    enabled: ok,
                    child: Opacity(
                      opacity: ok ? 1 : .4,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: ok ? () => Navigator.of(context).pop(ym) : null,
                        child: Container(
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: sel ? c.ink : c.bg,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: sel ? c.ink : c.line, width: .5),
                          ),
                          child: Text(
                            monthsAr[m - 1],
                            style: TextStyle(
                              fontSize: 13,
                              color: sel ? c.onInk : c.value,
                              fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ],
    );
  }
}

/// JS `String(+n)` for display of a stored number (0.085 → "0.085", 1 → "1").
String jsNum(double v) => v == v.truncateToDouble() && v.abs() < 1e15 ? v.toInt().toString() : v.toString();

/// Read-only field (`input[readonly]`: soft background, value colour).
class ReadOnlyBox extends StatelessWidget {
  const ReadOnlyBox(this.text, {super.key, this.semanticsLabel, this.numeric = true});
  final String text;
  final String? semanticsLabel;
  final bool numeric;
  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Semantics(
      label: semanticsLabel,
      value: text,
      readOnly: true,
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        alignment: AlignmentDirectional.centerStart,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: c.soft,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: c.line, width: .5),
        ),
        child: Text(
          text,
          textDirection: numeric ? TextDirection.ltr : null,
          style: numeric ? numberStyle(c, size: 16, weight: FontWeight.w400) : TextStyle(fontSize: 16, color: c.value),
        ),
      ),
    );
  }
}
