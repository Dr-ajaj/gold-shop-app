import 'package:gold_core/gold_core.dart' show tr;
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/theme/app_theme.dart';

/// 4-dot PIN entry with a 3×4 number pad (prototype `.lockpad`).
///
/// Calls [onComplete] with the 4 digits; bump [errorTick] to shake and clear.
class PinPad extends StatefulWidget {
  const PinPad({super.key, required this.onComplete, this.errorTick = 0, this.onBiometric, this.biometricLabel});
  final ValueChanged<String> onComplete;
  final int errorTick;
  final VoidCallback? onBiometric;
  final String? biometricLabel;

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> with SingleTickerProviderStateMixin {
  String _buf = '';
  late final AnimationController _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 400));

  @override
  void didUpdateWidget(PinPad old) {
    super.didUpdateWidget(old);
    if (old.errorTick != widget.errorTick) {
      setState(() => _buf = '');
      _shake.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _shake.dispose();
    super.dispose();
  }

  void _tap(String d) {
    if (_buf.length >= 4) return;
    setState(() => _buf += d);
    if (_buf.length == 4) {
      final pin = _buf;
      Future.delayed(const Duration(milliseconds: 120), () {
        if (mounted) widget.onComplete(pin);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    Widget key(String label, VoidCallback? onTap, {bool text = false, Key? k}) => SizedBox(
      width: 68,
      height: 68,
      child: onTap == null
          ? null
          : Semantics(
              button: true,
              label: label,
              child: GestureDetector(
                key: k,
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                child: Container(
                  alignment: Alignment.center,
                  decoration: text ? null : BoxDecoration(shape: BoxShape.circle, color: c.card, border: Border.all(color: c.line, width: .5)),
                  child: Text(label, textAlign: TextAlign.center, style: text ? TextStyle(fontSize: 14, color: c.value) : numberStyle(c, size: 28, weight: FontWeight.w500)),
                ),
              ),
            ),
    );
    final rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedBuilder(
          animation: _shake,
          builder: (context, child) {
            final dx = (1 - _shake.value) * 10 * (((_shake.value * 6).floor() % 2 == 0) ? 1 : -1);
            return Transform.translate(offset: Offset(_shake.isAnimating ? dx : 0, 0), child: child);
          },
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < 4; i++)
                Container(
                  key: ValueKey('pinDot$i'),
                  width: 14,
                  height: 14,
                  margin: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i < _buf.length ? c.value : Colors.transparent,
                    border: Border.all(color: c.value, width: 1.5),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        Directionality(
          textDirection: TextDirection.ltr,
          child: Column(
            children: [
              for (final r in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [for (final d in r) Padding(padding: const EdgeInsets.symmetric(horizontal: 11), child: key(d, () => _tap(d), k: ValueKey('pin$d')))],
                  ),
                ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 11), child: key(widget.biometricLabel ?? '', widget.onBiometric, text: true, k: const ValueKey('pinBio'))),
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 11), child: key('0', () => _tap('0'), k: const ValueKey('pin0'))),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 11),
                    child: key(tr('مسح'), () => setState(() => _buf = _buf.isEmpty ? '' : _buf.substring(0, _buf.length - 1)), text: true, k: const ValueKey('pinDel')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
