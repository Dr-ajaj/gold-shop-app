import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/theme/app_theme.dart';

enum PillKind {
  /// Gold background (`.btn`).
  primary,

  /// Card background + hairline (`.btn.ghost`).
  ghost,

  /// Dark brown (`.gbtn.dark`).
  dark,

  /// Ghost with red text (`.btn.ghost.danger`).
  danger,

  /// WhatsApp green (`.btn.wa`).
  whatsapp,
}

enum PillSize {
  /// 48 px (`.btn`).
  md(48, 16, 22),

  /// 40 px (`.btn.sm`).
  sm(40, 14, 18),

  /// 34 px (`.btn.xs`).
  xs(34, 13, 14),

  /// 52 px (login `.gbtn`).
  lg(52, 16, 24);

  const PillSize(this.height, this.fontSize, this.hPad);
  final double height;
  final double fontSize;
  final double hPad;
}

/// Oval button of the prototype: fully rounded, consistent heights per size.
class PillButton extends StatelessWidget {
  const PillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.kind = PillKind.primary,
    this.size = PillSize.md,
    this.icon,
    this.expand = false,
    this.busy = false,
    this.semanticLabel,
  });

  final String label;
  final VoidCallback? onPressed;
  final PillKind kind;
  final PillSize size;
  final Widget? icon;

  /// Full width (`.block`).
  final bool expand;

  /// Shows a small spinner and ignores taps.
  final bool busy;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final (Color bg, Color fg, Color border) = switch (kind) {
      PillKind.primary => (c.primary, c.onPrimary, c.primary),
      PillKind.ghost => (c.card, c.value, c.line),
      PillKind.dark => (c.value, const Color(0xFFF7F3ED), c.value),
      PillKind.danger => (c.card, c.danger, c.line),
      PillKind.whatsapp => (const Color(0xFF2F6B4F), Colors.white, const Color(0xFF2F6B4F)),
    };
    final enabled = onPressed != null && !busy;
    final child = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (busy)
          SizedBox.square(dimension: size.fontSize + 2, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
        else if (icon != null)
          IconTheme.merge(data: IconThemeData(color: fg, size: size.fontSize + 4), child: icon!),
        if (busy || icon != null) const SizedBox(width: 10),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontFamily: AppFonts.body, fontWeight: FontWeight.w700, fontSize: size.fontSize, color: fg),
          ),
        ),
      ],
    );
    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel,
      child: Opacity(
        opacity: onPressed == null ? .5 : 1,
        child: Material(
          color: bg,
          shape: StadiumBorder(side: BorderSide(color: border, width: .5)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: enabled ? onPressed : null,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: size.height, minWidth: size.height),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: size.hPad),
                child: Center(widthFactor: expand ? null : 1, child: child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Round 36 px icon button with hairline (`.icbtn`), optionally spinning.
class RoundIconButton extends StatefulWidget {
  const RoundIconButton({super.key, required this.icon, required this.onPressed, required this.tooltip, this.spinning = false});
  final IconData icon;
  final VoidCallback? onPressed;
  final String tooltip;
  final bool spinning;

  @override
  State<RoundIconButton> createState() => _RoundIconButtonState();
}

class _RoundIconButtonState extends State<RoundIconButton> with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(RoundIconButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    if (widget.spinning && !MediaQuery.disableAnimationsOf(context)) {
      _spin.repeat();
    } else {
      _spin.stop();
      _spin.value = 0;
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Tooltip(
      message: widget.tooltip,
      child: Material(
        color: c.card,
        shape: CircleBorder(side: BorderSide(color: c.line, width: .5)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onPressed,
          child: SizedBox.square(
            dimension: 36,
            child: RotationTransition(
              turns: ReverseAnimation(_spin),
              child: Icon(widget.icon, size: 18, color: c.value),
            ),
          ),
        ),
      ),
    );
  }
}
