import 'package:gold_shop_app/core/layout/direction.dart';
import 'package:gold_core/gold_core.dart' show Terms;
import 'package:gold_shop_app/core/layout/discard_guard.dart';
import 'package:gold_core/gold_core.dart' show NumMask, tr;
import 'package:gold_shop_app/data/showcase.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/layout/adaptive.dart';
import 'package:gold_shop_app/core/layout/close_x.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/lira_text.dart';

/// Wraps latin digits/symbols (LRE ... PDF) so they keep left-to-right order inside RTL text.
String ltr(String s) => '\u202A$s\u202C';

const _waGreen = Color(0xFF2F6B4F);
const _debtBg = Color(0xFFF3E3D6);
const _debtFg = Color(0xFF6B2E1F);
const _paidBg = Color(0xFFE5EAD9);

/// Rounded ivory card (prototype `.card`).
class ShopCard extends StatelessWidget {
  const ShopCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.margin});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Container(
      margin: margin ?? const EdgeInsets.only(bottom: 16),
      padding: padding,
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.line, width: .5),
      ),
      child: child,
    );
  }
}

/// Card heading (`.card h2`) with an optional trailing widget.
class CardTitle extends StatelessWidget {
  const CardTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontFamily: AppFonts.heading, fontSize: 17, fontWeight: FontWeight.w700, color: c.label),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

enum BtnKind { primary, ghost, wa, danger }

enum BtnSize { md, sm, xs }

/// Pill button (prototype `.btn`, `.btn.ghost`, `.btn.wa`).
class PillButton extends StatelessWidget {
  const PillButton(
    this.label, {
    super.key,
    required this.onPressed,
    this.kind = BtnKind.primary,
    this.size = BtnSize.md,
    this.block = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final BtnKind kind;
  final BtnSize size;
  final bool block;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final h = switch (size) {
      BtnSize.md => 48.0,
      BtnSize.sm => 40.0,
      BtnSize.xs => 34.0,
    };
    final fs = switch (size) {
      BtnSize.md => 16.0,
      BtnSize.sm => 14.0,
      BtnSize.xs => 13.0,
    };
    final (bg, fg, side) = switch (kind) {
      BtnKind.primary => (c.primary, c.onPrimary, BorderSide.none),
      BtnKind.wa => (_waGreen, Colors.white, BorderSide.none),
      BtnKind.ghost => (c.card, c.value, BorderSide(color: c.line, width: .5)),
      BtnKind.danger => (c.card, c.danger, BorderSide(color: c.line, width: .5)),
    };
    final btn = TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        backgroundColor: bg,
        foregroundColor: fg,
        disabledBackgroundColor: bg.withValues(alpha: .5),
        disabledForegroundColor: fg.withValues(alpha: .5),
        minimumSize: Size(size == BtnSize.xs ? 0 : 48, h),
        padding: EdgeInsets.symmetric(horizontal: size == BtnSize.xs ? 14 : 20),
        shape: StadiumBorder(side: side),
        textStyle: TextStyle(fontFamily: AppFonts.body, fontWeight: FontWeight.w700, fontSize: fs),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(label),
    );
    return block ? SizedBox(width: double.infinity, child: btn) : btn;
  }
}

/// Pill segmented control (`.seg`).
class Seg<T> extends StatelessWidget {
  const Seg({super.key, required this.options, required this.value, required this.onChanged, this.small = false, this.locked = const {}, this.onLocked});
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;
  final bool small;

  /// Drawn faint; a tap calls [onLocked] instead of [onChanged].
  final Set<T> locked;
  final ValueChanged<T>? onLocked;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: c.soft, borderRadius: BorderRadius.circular(999)),
      child: Row(
        children: [
          for (final (v, label) in options)
            Expanded(
              child: Semantics(
                button: true,
                selected: v == value,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => locked.contains(v) ? onLocked?.call(v) : onChanged(v),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    height: small ? 36 : 42,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                      color: v == value ? c.card : Colors.transparent,
                      borderRadius: BorderRadius.circular(999),
                      border: v == value ? Border.all(color: c.line, width: .5) : null,
                    ),
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: small ? 13 : 14,
                        color: v == value ? c.value : c.label.withValues(alpha: locked.contains(v) ? .4 : 1),
                        fontWeight: v == value ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Small rounded tag: debt (red), paid (green) or neutral.
enum TagKind { debt, paid, neutral }

class TagPill extends StatelessWidget {
  const TagPill(this.text, {super.key, this.kind = TagKind.neutral});
  final String text;
  final TagKind kind;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final (bg, fg) = switch (kind) {
      TagKind.debt => (_debtBg, _debtFg),
      TagKind.paid => (_paidBg, c.ok),
      TagKind.neutral => (c.soft, c.value),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: kind == TagKind.neutral ? Border.all(color: c.line, width: .5) : null,
      ),
      child: Text(text, style: TextStyle(fontSize: 12, color: fg)),
    );
  }
}

/// Label/value line (`.kv`).
class KvRow extends StatelessWidget {
  const KvRow(this.label, this.value, {super.key, this.valueColor, this.bold = false});
  final String label;
  final String value;
  final Color? valueColor;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(color: c.label, fontSize: 14)),
          Flexible(
            child: LiraText(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(color: valueColor ?? c.value, fontWeight: bold ? FontWeight.w700 : FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

/// Big result number with a caption (`.hero`).
class HeroValue extends StatelessWidget {
  const HeroValue({super.key, required this.label, required this.value, this.caption, this.negative = false, this.size = 28});
  final String label;
  final String value;
  final String? caption;
  final bool negative;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
      decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.line, width: .5)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 13, color: c.label)),
          const SizedBox(height: 2),
          LiraText(value, textDirection: TextDirection.ltr, style: numberStyle(c, size: size).copyWith(color: negative && !NumMask.on ? c.danger : c.value)),
          if (caption != null) Text(caption!, style: TextStyle(fontSize: 12, color: c.label)),
        ],
      ),
    );
  }
}

/// Small stat tile (`.stat`).
class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.label, required this.value, this.negative = false});
  final String label;
  final String value;
  final bool negative;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.line, width: .5)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: c.label)),
          const SizedBox(height: 2),
          LiraText(value, style: numberStyle(c, size: 15).copyWith(color: negative && !NumMask.on ? c.danger : c.value)),
        ],
      ),
    );
  }
}

/// Settings-style list container: rounded card with row dividers.
class ListCard extends StatelessWidget {
  const ListCard({super.key, required this.children, this.flatTop = false});
  final List<Widget> children;

  /// Joined under a group header (no top border/radius).
  final bool flatTop;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Container(
      margin: EdgeInsets.only(bottom: flatTop ? 0 : 16),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.vertical(top: Radius.circular(flatTop ? 0 : 16), bottom: const Radius.circular(16)),
        border: Border.all(color: c.line, width: .5),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: .5, thickness: .5, color: c.line),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// Icon square used in list rows.
class IconBox extends StatelessWidget {
  const IconBox(this.icon, {super.key, this.gold = false, this.soft = false, this.round = false, this.text});
  final IconData? icon;
  final bool gold;
  final bool soft;
  final bool round;

  /// Letter inside instead of an icon (avatar).
  final String? text;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    // At night a plain box is the soft charcoal with a gold icon (a row of
    // gold squares would shout).
    final bg = gold ? c.primary : (soft || c.dark ? c.soft : c.ink);
    final fg = gold ? c.onPrimary : (soft ? c.value : c.dark ? c.primary : c.onInk);
    return Container(
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        shape: round ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: round ? null : BorderRadius.circular(9),
        border: soft ? Border.all(color: c.line, width: .5) : null,
      ),
      child: text != null
          ? Text(text!, style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 15))
          : Icon(icon, size: 18, color: fg),
    );
  }
}

/// Tappable list row (`.lrow`).
class ListRow extends StatelessWidget {
  const ListRow({super.key, this.leading, required this.title, this.subtitle, this.trailing, this.onTap, this.chevron = true, this.subtitleLtr = false});
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool chevron;
  final bool subtitleLtr;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 12)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LiraText(title, style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 16)),
                    if (subtitle != null)
                      LiraText(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textDirection: subtitleLtr ? TextDirection.ltr : null,
                        textAlign: subtitleLtr ? startSide : null,
                        style: TextStyle(fontSize: 12, color: c.label),
                      ),
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 8), trailing!],
              if (onTap != null && chevron) Icon(Icons.chevron_right, color: c.line, size: 24),
            ],
          ),
        ),
      ),
    );
  }
}

/// Toggle row (`.tg` + `.sw`).
class ToggleRow extends StatelessWidget {
  const ToggleRow({super.key, this.leading, required this.title, this.subtitle, required this.value, required this.onChanged});
  final Widget? leading;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Row(
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 12)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 16)),
                  if (subtitle != null) Text(subtitle!, style: TextStyle(fontSize: 12, color: c.label)),
                ],
              ),
            ),
            Switch(
              value: value,
              onChanged: onChanged,
              activeThumbColor: Colors.white,
              activeTrackColor: c.primary,
              inactiveThumbColor: Colors.white,
              inactiveTrackColor: c.line,
              trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
            ),
          ],
        ),
      ),
    );
  }
}

/// Secondary page with a back link (prototype `.spage`).
class SubPage extends StatelessWidget {
  const SubPage({super.key, required this.title, required this.child, this.backLabel, this.actions});
  final String title;
  /// Null = «الإعدادات».
  final String? backLabel;
  final Widget child;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        centerTitle: true,
        toolbarHeight: 52,
        shape: Border(bottom: BorderSide(color: c.line, width: .5)),
        leadingWidth: 120,
        leading: Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: Icon(Icons.chevron_left, color: c.primaryPress),
            label: Text(backLabel ?? SubPageBackLabel.of(context) ?? tr('الإعدادات'), style: TextStyle(color: c.primaryPress, fontWeight: FontWeight.w700)),
          ),
        ),
        title: Text(title, style: const TextStyle(fontSize: 17)),
        actions: actions,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          child: Center(
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: child),
          ),
        ),
      ),
    );
  }
}

/// The back label of the [SubPage] below it when the page names none: a
/// page opened from another section names that section (the rail's
/// «المعروضات» and «المخزون»).
class SubPageBackLabel extends InheritedWidget {
  const SubPageBackLabel({super.key, required this.label, required super.child});
  final String label;

  static String? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<SubPageBackLabel>()?.label;

  @override
  bool updateShouldNotify(SubPageBackLabel old) => old.label != label;
}

/// Opens [builder] in a bottom sheet padded for the keyboard (a centred
/// dialog on desktop).
Future<T?> showShopSheet<T>(BuildContext context, WidgetBuilder builder, {bool closeButton = true}) {
  final c = context.shop;
  if (isDesktopLayout(context)) {
    return showDesktopDialog<T>(
      context,
      background: c.bg,
      closeButton: closeButton,
      builder: (ctx) => SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [DiscardGuard(child: builder(ctx))]),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    // Sample shop: a drag would skip the «تجاهل التغييرات؟» question.
    enableDrag: !isSaudiMode(context),
    useSafeArea: true,
    backgroundColor: c.bg,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (ctx) => (closeButton ? withCloseX : _plain)(ctx, Padding(
      padding: EdgeInsets.fromLTRB(16, 10, 16, 16 + MediaQuery.viewInsetsOf(ctx).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(color: c.line, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            DiscardGuard(child: builder(ctx)),
          ],
        ),
      ),
    )),
  );
}

Widget _plain(BuildContext context, Widget child) => child;

/// Sheet title (`.sheet h3`).
class SheetTitle extends StatelessWidget {
  const SheetTitle(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    // Clear of the ✕ of the sample shop.
    padding: EdgeInsets.fromLTRB(isSaudiMode(context) ? 40 : 0, 0, isSaudiMode(context) ? 40 : 0, 12),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(fontFamily: AppFonts.heading, fontSize: 19, fontWeight: FontWeight.w700, color: context.shop.value),
    ),
  );
}

/// Red error line under a form.
class ErrorLine extends StatelessWidget {
  const ErrorLine(this.text, {super.key});
  final String? text;
  @override
  Widget build(BuildContext context) => (text == null || text!.isEmpty)
      ? const SizedBox(height: 4)
      : Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(text!, style: TextStyle(color: context.shop.danger, fontSize: 13)),
        );
}

/// Labelled input (theme supplies the look).
class LabeledField extends StatelessWidget {
  const LabeledField({
    super.key,
    required this.label,
    this.controller,
    this.keyboardType,
    this.onChanged,
    this.hint,
    this.numeric = false,
    this.readOnly = false,
    this.fieldKey,
    this.autofocus = false,
    this.textInputAction,
    this.focusNode,
  });
  final String label;
  final TextEditingController? controller;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;
  final String? hint;

  /// Digits/latin content: left-to-right, number font.
  final bool numeric;
  final bool readOnly;
  final Key? fieldKey;
  final bool autofocus;
  final TextInputAction? textInputAction;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        key: fieldKey,
        controller: controller,
        focusNode: focusNode,
        keyboardType: keyboardType ?? (numeric ? const TextInputType.numberWithOptions(decimal: true) : null),
        onChanged: onChanged,
        readOnly: readOnly,
        autofocus: autofocus,
        textInputAction: textInputAction,
        // «وضع الخصوصية»: amounts / weights show ★ for the developer account
        // (e-mail and phone fields pass their own keyboard and stay visible).
        obscureText: numeric && keyboardType == null && NumMask.on,
        obscuringCharacter: '★',
        textDirection: numeric ? TextDirection.ltr : null,
        textAlign: numeric ? startSide : TextAlign.start,
        style: numeric ? numberStyle(c, size: 16, weight: FontWeight.w500) : null,
        decoration: InputDecoration(labelText: label, hintText: hint, floatingLabelBehavior: FloatingLabelBehavior.always),
      ),
    );
  }
}

/// Confirmation dialog; returns true when confirmed.
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool danger = false,
}) async {
  final c = context.shop;
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: c.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Text(title, style: const TextStyle(fontFamily: AppFonts.heading, fontSize: 18)),
      content: Text(message),
      actionsAlignment: MainAxisAlignment.center,
      actions: [
        Row(
          children: [
            Expanded(child: PillButton(tr('إلغاء'), kind: BtnKind.ghost, size: BtnSize.sm, onPressed: () => Navigator.pop(ctx, false))),
            const SizedBox(width: 10),
            Expanded(
              child: PillButton(confirmLabel, kind: danger ? BtnKind.danger : BtnKind.primary, size: BtnSize.sm, onPressed: () => Navigator.pop(ctx, true)),
            ),
          ],
        ),
      ],
    ),
  );
  return r ?? false;
}

/// Short floating message (`.toast`).
void showToast(BuildContext context, String message) {
  final m = ScaffoldMessenger.maybeOf(context);
  m?.hideCurrentSnackBar();
  m?.showSnackBar(SnackBar(content: Text(message, textAlign: TextAlign.center), duration: const Duration(milliseconds: 1800)));
}

/// Read-only field that opens the date picker; value is `yyyy-MM-dd`.
class DateField extends StatelessWidget {
  const DateField({super.key, required this.label, required this.value, required this.onChanged, this.first, this.last});
  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  final DateTime? first;
  final DateTime? last;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () async {
          final p = value.split('-').map(int.parse).toList();
          final lo = first ?? DateTime(2020);
          final hi = last ?? DateTime(2100);
          var init = DateTime(p[0], p[1], p[2]);
          if (init.isAfter(hi)) init = hi;
          if (init.isBefore(lo)) init = lo;
          final picked = await showDatePicker(
            context: context,
            initialDate: init,
            firstDate: lo,
            lastDate: hi,
            locale: Locale(Terms.english ? 'en' : 'ar'),
          );
          if (picked != null) {
            onChanged('${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}');
          }
        },
        child: InputDecorator(
          decoration: InputDecoration(labelText: label, floatingLabelBehavior: FloatingLabelBehavior.always),
          child: Text(value, textDirection: TextDirection.ltr, textAlign: startSide, style: numberStyle(c, size: 16, weight: FontWeight.w500)),
        ),
      ),
    );
  }
}
