import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/supabase/free_version.dart' show kRenewShortcutName;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../domain/free_logic.dart';
import '../settings_providers.dart';
import '../widgets/kit.dart';
import 'free_explainer.dart';

/// النسخة المجانية: countdown, تجديد, and the animated explainer.
class FreeVersionPage extends ConsumerStatefulWidget {
  const FreeVersionPage({super.key});

  @override
  ConsumerState<FreeVersionPage> createState() => _FreeVersionPageState();
}

class _FreeVersionPageState extends ConsumerState<FreeVersionPage> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final exp = ref.watch(freeExpiryProvider).value;
    return SubPage(
      title: 'النسخة المجانية',
      child: Builder(
        builder: (context) {
          if (exp == null) {
            return ShopCard(child: Center(child: Padding(padding: const EdgeInsets.all(10), child: Text('هاي نسخة مدفوعة، ما بتحتاج تجديد ✓', style: TextStyle(color: c.label)))));
          }
          final left = freeLeft(exp.expiresAt, ref.read(clockProvider).now());
          Widget unit(int v, String label) => Container(
            constraints: const BoxConstraints(minWidth: 62),
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.line, width: .5)),
            child: Column(
              children: [
                Text(v.toString().padLeft(2, '0'), style: numberStyle(c, size: 22)),
                Text(label, style: TextStyle(fontSize: 11, color: c.label)),
              ],
            ),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ShopCard(
                child: Column(
                  children: [
                    Text('النسخة المجانية · بتنتهي بعد', style: TextStyle(fontSize: 13, color: c.label)),
                    const SizedBox(height: 8),
                    Row(
                      key: const ValueKey('countdown'),
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        unit(left.unitDays, 'يوم'),
                        const SizedBox(width: 10),
                        unit(left.unitHours, 'ساعة'),
                        const SizedBox(width: 10),
                        unit(left.unitMinutes, 'دقيقة'),
                        const SizedBox(width: 10),
                        unit(left.unitSeconds, 'ثانية'),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(value: left.fraction, minHeight: 8, backgroundColor: c.soft, color: left.low ? c.danger : c.primary),
                    ),
                    const SizedBox(height: 6),
                    Text('${left.label} من 7 أيام', key: const ValueKey('daysLeft'), style: TextStyle(fontSize: 13, color: c.label)),
                  ],
                ),
              ),
              PillButton('تجديد', block: true, onPressed: () => showRenewSheet(context, ref)),
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 4),
                child: Text('رح ينفتح SideStore ويجدد لحالو، وبعدين ارجع', key: const ValueKey('renewNote'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: c.label)),
              ),
              PillButton('تجهيز التجديد التلقائي (مرة وحدة)', kind: BtnKind.ghost, size: BtnSize.sm, block: true, onPressed: () => showRenewSetupSheet(context)),
              const SizedBox(height: 10),
              PillButton('شرح تفعيل النسخة المجانية', kind: BtnKind.ghost, size: BtnSize.sm, block: true, onPressed: () => showFreeExplainer(context)),
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text('النسخة المجانية لازم تتجدّد كل 7 أيام عن طريق SideStore. النسخة المدفوعة ما بتحتاج تجديد.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: c.label)),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// One-time setup of the Shortcut that runs SideStore's «Refresh All Apps»
/// (SideStore has no refresh URL; see [ProvisionFreeVersionService.renew]).
Future<void> showRenewSetupSheet(BuildContext context) => showShopSheet<void>(context, (ctx) {
  final c = ctx.shop;
  Widget step(String n, String t) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$n. ', style: TextStyle(fontWeight: FontWeight.w700, color: c.value)),
        Expanded(child: Text(t, style: TextStyle(fontSize: 13, color: c.value, height: 1.5))),
      ],
    ),
  );
  return Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SheetTitle('تجهيز التجديد التلقائي'),
      step('1', 'افتح تطبيق «الاختصارات» واعمل اختصار جديد.'),
      step('2', 'ضيف إجراء SideStore ← «Refresh All Apps».'),
      step('3', 'سمّي الاختصار بالضبط: «$kRenewShortcutName»'),
      const SizedBox(height: 6),
      PillButton('فتح الاختصارات', block: true, onPressed: () => launchUrl(Uri.parse('shortcuts://create-shortcut'), mode: LaunchMode.externalApplication)),
      const SizedBox(height: 10),
      PillButton('نسخ الاسم', kind: BtnKind.ghost, block: true, onPressed: () async {
        await Clipboard.setData(const ClipboardData(text: kRenewShortcutName));
        if (ctx.mounted) showToast(ctx, 'تم النسخ ✓');
      }),
    ],
  );
});

/// تجديد: progress sheet while SideStore re-signs the app.
Future<void> showRenewSheet(BuildContext context, WidgetRef ref) {
  return showShopSheet<void>(context, (ctx) => _RenewSheet(ref: ref));
}

class _RenewSheet extends StatefulWidget {
  const _RenewSheet({required this.ref});
  final WidgetRef ref;
  @override
  State<_RenewSheet> createState() => _RenewSheetState();
}

class _RenewSheetState extends State<_RenewSheet> with SingleTickerProviderStateMixin {
  late final AnimationController _bar = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));
  bool _done = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _bar.addListener(() => setState(() {}));
    _run();
  }

  Future<void> _run() async {
    // The bar fills to 90% while SideStore opens, and completes once the service answers.
    _bar.animateTo(.9, curve: Curves.easeOut);
    try {
      final ok = await widget.ref.read(freeVersionServiceProvider).renew();
      if (!mounted) return;
      if (!ok) {
        _bar.stop();
        setState(() => _error = 'ما قدرنا نفتح SideStore، تأكد إنو منزّلو وجرّب مرة ثانية');
        return;
      }
      await _bar.animateTo(1, duration: const Duration(milliseconds: 300));
      if (!mounted) return;
      widget.ref.invalidate(freeExpiryProvider);
      setState(() => _done = true);
      await Future<void>.delayed(const Duration(milliseconds: 900));
      if (!mounted) return;
      Navigator.pop(context);
      showToast(context, 'بلّش التجديد · ارجع للتطبيق بعد ما يخلص ✓');
    } on Object {
      if (mounted) {
        _bar.stop();
        setState(() => _error = 'تعذّر التجديد، جرّب مرة ثانية');
      }
    }
  }

  @override
  void dispose() {
    _bar.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final pct = (_bar.value * 100).round();
    final msg = _done ? 'انفتح SideStore ✓' : (_bar.value > .15 ? 'SideStore عم يجدّد توقيع التطبيق…' : 'عم يفتح SideStore…');
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SheetTitle('تجديد النسخة المجانية'),
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(msg, key: const ValueKey('renewMsg'), style: _done ? TextStyle(color: c.ok, fontSize: 18, fontWeight: FontWeight.w700) : TextStyle(fontSize: 13, color: c.label)),
          ),
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(value: _bar.value, minHeight: 8, backgroundColor: c.soft, color: c.primary),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(_error ?? '$pct%', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: _error == null ? c.label : c.danger)),
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          PillButton('إغلاق', kind: BtnKind.ghost, onPressed: () => Navigator.pop(context)),
        ],
      ],
    );
  }
}
