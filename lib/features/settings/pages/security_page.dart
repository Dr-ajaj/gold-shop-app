import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_core/gold_core.dart' show tx;
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/theme/app_theme.dart';
import '../data/app_lock.dart';
import '../settings_providers.dart';
import '../widgets/kit.dart';
import '../widgets/pin_pad.dart';

/// الأمان: app lock with Face ID / fingerprint or a PIN.
class SecurityPage extends ConsumerWidget {
  const SecurityPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lock = ref.watch(appLockProvider);
    return SubPage(
      title: 'الأمان',
      child: ListenableBuilder(
        listenable: lock,
        builder: (context, _) {
          final c = context.shop;
          final cfg = lock.config;
          final hasFace = lock.available.contains(BiometricKind.face);
          final hasFinger = lock.available.contains(BiometricKind.fingerprint);
          Future<void> toggleBio(BiometricKind k, bool on) async {
            final ok = await lock.setBiometric(k, on);
            if (!context.mounted) return;
            if (!ok) {
              showToast(context, tx('لم يتم التحقق، ولم يُفعَّل القفل', 'لم يتم التحقق، ولم يُفعّل القفل'));
            } else {
              showToast(context, on ? 'تم التشغيل ✓' : 'تم الإيقاف');
            }
          }

          Future<void> togglePin(bool on) async {
            if (on) {
              final pin = await _askNewPin(context);
              if (pin == null || !context.mounted) return;
              await lock.setPin(pin);
              if (context.mounted) showToast(context, 'تم التشغيل ✓');
            } else {
              await lock.disablePin();
              if (context.mounted) showToast(context, 'تم الإيقاف');
            }
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListCard(
                children: [
                  if (hasFace || cfg.face)
                  ToggleRow(
                    key: const ValueKey('lockFace'),
                    leading: const IconBox(Icons.face_outlined),
                    title: 'Face ID',
                    subtitle: 'فتح التطبيق بالوجه',
                    value: cfg.face,
                    onChanged: (v) => toggleBio(BiometricKind.face, v),
                  ),
                  if (hasFinger || cfg.finger)
                  ToggleRow(
                    key: const ValueKey('lockFinger'),
                    leading: const IconBox(Icons.fingerprint),
                    title: 'بصمة الإصبع',
                    subtitle: 'فتح التطبيق بالبصمة',
                    value: cfg.finger,
                    onChanged: (v) => toggleBio(BiometricKind.fingerprint, v),
                  ),
                  ToggleRow(
                    key: const ValueKey('lockPin'),
                    leading: const IconBox(Icons.dialpad),
                    title: 'رمز PIN',
                    subtitle: '4 أرقام',
                    value: cfg.pin,
                    onChanged: togglePin,
                  ),
                ],
              ),
              PillButton(tx('جرّب شاشة القفل الآن', 'تجربة شاشة القفل الآن'), block: true, onPressed: cfg.any ? lock.lockNow : null),
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(tx('يُقفل تلقائياً عند العودة إلى التطبيق بعد بقائه في الخلفية أكثر من ${lock.relockAfter.inSeconds} ثانية.', 'يُقفل التطبيق تلقائياً عند العودة إليه بعد بقائه في الخلفية أكثر من ${lock.relockAfter.inSeconds} ثانية.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: c.label)),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Asks for a new 4-digit PIN twice; returns it, or null when cancelled.
Future<String?> _askNewPin(BuildContext context) => showShopSheet<String>(context, (_) => const _NewPinSheet(), closeButton: false);

class _NewPinSheet extends StatefulWidget {
  const _NewPinSheet();
  @override
  State<_NewPinSheet> createState() => _NewPinSheetState();
}

class _NewPinSheetState extends State<_NewPinSheet> {
  String? _first;
  int _err = 0;
  String? _msg;

  void _done(String pin) {
    if (_first == null) {
      setState(() {
        _first = pin;
        _msg = null;
      });
    } else if (_first == pin) {
      Navigator.pop(context, pin);
    } else {
      setState(() {
        _first = null;
        _err++;
        _msg = tx('الرمزان غير متطابقين، ابدأ من جديد', 'الرمزان غير متطابقين، ابدأ من جديد');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SheetTitle(_first == null ? 'اختر رمز PIN من 4 أرقام' : 'أعد كتابة الرمز للتأكيد'),
        if (_msg != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_msg!, style: TextStyle(color: c.danger, fontSize: 13))),
        PinPad(key: ValueKey(_first == null), onComplete: _done, errorTick: _err),
        const SizedBox(height: 12),
        PillButton('إلغاء', kind: BtnKind.ghost, onPressed: () => Navigator.pop(context)),
      ],
    );
  }
}
