/// «اطلب الموافقة من الدعم» on «جهاز جديد بانتظار الموافقة» (Saudi base, shop
/// server v202, 2026-12-30): the developer gets the request on his phone and in
/// «قاعدة البيانات»; no chat. After a send the button waits [deviceHelpGap]
/// with a small countdown, then one more send is allowed (the server keeps
/// [deviceHelpPerDay] a day). «تحديث» below stays the way in once approved.
library;

import 'dart:async';

import 'package:flutter/services.dart' show LengthLimitingTextInputFormatter;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/widgets.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:material_ui/material_ui.dart';

class DeviceHelpBox extends ConsumerStatefulWidget {
  const DeviceHelpBox({super.key});

  @override
  ConsumerState<DeviceHelpBox> createState() => _DeviceHelpBoxState();
}

class _DeviceHelpBoxState extends ConsumerState<DeviceHelpBox> {
  DeviceHelp? _h;
  String? _error;
  bool _busy = false;

  /// Left before the next send; counted down here once a second.
  Duration _left = Duration.zero;
  Timer? _tick;
  final _note = TextEditingController();

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  @override
  void dispose() {
    _tick?.cancel();
    _note.dispose();
    super.dispose();
  }

  void _take(DeviceHelp h) {
    _h = h;
    _left = h.wait;
    _tick?.cancel();
    if (_left > Duration.zero) {
      _tick = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) return t.cancel();
        setState(() => _left -= const Duration(seconds: 1));
        if (_left <= Duration.zero) {
          _left = Duration.zero;
          t.cancel();
        }
      });
    }
  }

  Future<void> _read() async {
    try {
      final h = await ref.read(deviceHelpProvider)!.state();
      if (mounted) setState(() => _take(h));
    } on DataException catch (_) {
      // The button still works; the server says what is wrong when pressed.
      if (mounted) setState(() => _h = const DeviceHelp());
    }
  }

  Future<void> _send() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() => (_busy = true, _error = null));
    try {
      final h = await ref.read(deviceHelpProvider)!.request(_note.text);
      if (mounted) setState(() => _take(h));
    } on DataException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
      await _read();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop, h = _h;
    final sent = h?.sent ?? false;
    final left = h?.leftToday ?? deviceHelpPerDay;
    return Column(
      key: const ValueKey('deviceHelp'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (sent)
          Container(
            key: const ValueKey('deviceHelpSent'),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: c.line, width: .5)),
            child: Row(
              children: [
                Icon(Icons.mark_email_read_outlined, size: 22, color: c.primary),
                const SizedBox(width: 12),
                Expanded(child: Text(tr('تم إرسال طلبك، وسيُراجع خلال وقت قصير.'), style: TextStyle(color: c.value, fontSize: 14, height: 1.5))),
              ],
            ),
          )
        else
          TextField(
            key: const ValueKey('deviceHelpNote'),
            controller: _note,
            inputFormatters: [LengthLimitingTextInputFormatter(deviceHelpNoteMax)],
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => _send(),
            decoration: InputDecoration(
              hintText: tr('ملاحظة قصيرة للدعم (اختياري)'),
              filled: true,
              fillColor: c.card,
              contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide(color: c.line, width: .5)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide(color: c.line, width: .5)),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide(color: c.primary)),
            ),
          ),
        const SizedBox(height: 10),
        if (sent && left == 0)
          Text(tr('وصلت إلى حد الطلبات لهذا اليوم.'), key: const ValueKey('deviceHelpDone'), textAlign: TextAlign.center, style: TextStyle(color: c.label, fontSize: 13))
        else
          PillButton(
            key: ValueKey(sent ? 'deviceHelpResend' : 'deviceHelpAsk'),
            label: !sent
                ? tr('اطلب الموافقة من الدعم')
                : _left > Duration.zero
                ? tr('إعادة الإرسال بعد {0}', [deviceHelpClock(_left)])
                : tr('أعد إرسال الطلب'),
            kind: PillKind.ghost,
            expand: true,
            busy: _busy,
            icon: Icon(sent && _left > Duration.zero ? Icons.timer_outlined : Icons.support_agent_rounded),
            onPressed: h == null || _busy || _left > Duration.zero ? null : _send,
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Semantics(
              liveRegion: true,
              child: Text(_error!, key: const ValueKey('deviceHelpError'), textAlign: TextAlign.center, style: TextStyle(color: c.danger, fontSize: 13, height: 1.5)),
            ),
          ),
      ],
    );
  }
}
