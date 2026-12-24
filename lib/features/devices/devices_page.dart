import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/settings/widgets/kit.dart';
import 'package:material_ui/material_ui.dart';

import 'device_access.dart';

/// Owner's page: devices waiting for approval, approved devices, people.
class DevicesPage extends ConsumerWidget {
  const DevicesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final a = ref.watch(deviceAccessProvider);
    final n = ref.read(deviceAccessProvider.notifier);
    final waiting = a.devices.where((d) => d.status == DeviceStatus.pending).toList();
    final others = a.devices.where((d) => d.status != DeviceStatus.pending).toList();
    final staff = {
      for (final d in a.devices)
        if (!d.isOwner) d.person,
    };

    void approve(ShopDevice d) {
      final e = a.approveError(d.id, Actor.owner);
      if (e == null) return n.set(a.approve(d.id, Actor.owner));
      showToast(context, switch (e) {
        ApproveError.personFull => tx('وصل لحد أجهزته — احظر جهازه القديم أول', 'بلغ حد أجهزته — احظر جهازه القديم أولاً'),
        ApproveError.shopFull => tx('وصلت لحد أجهزة المحل', 'بلغت حد أجهزة المحل'),
        ApproveError.developerLock => tx('مقفول من المطوّر', 'مقفل من المطوّر'),
      });
    }

    Widget row(ShopDevice d, List<Widget> actions) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          IconBox(d.label.contains('Windows') ? Icons.computer_rounded : Icons.smartphone_rounded, soft: true),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(d.person, style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 16)),
                Text(
                  d.label,
                  textDirection: TextDirection.ltr,
                  style: TextStyle(fontSize: 12, color: c.label),
                ),
              ],
            ),
          ),
          for (final w in actions) Padding(padding: const EdgeInsetsDirectional.only(start: 8), child: w),
        ],
      ),
    );

    PillButton button(String label, VoidCallback onTap, {BtnKind kind = BtnKind.ghost, Key? key}) => PillButton(label, key: key, size: BtnSize.xs, kind: kind, onPressed: onTap);

    return SubPage(
      title: 'الأجهزة',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tx('${a.approvedCount} من ${a.shopLimit} أجهزة بالمحل. كل جهاز أو متصفح جديد بينتظر موافقتك.', '${a.approvedCount} من ${a.shopLimit} أجهزة في المحل. كل جهاز أو متصفح جديد ينتظر موافقتك.'),
            style: TextStyle(color: c.label, height: 1.6),
          ),
          const SizedBox(height: 14),
          if (waiting.isNotEmpty) ...[
            const CardTitle('بانتظار الموافقة'),
            ListCard(
              children: [
                for (final d in waiting)
                  row(d, [button('موافقة', () => approve(d), kind: BtnKind.primary, key: ValueKey('approve${d.id}')), button('رفض', () => n.set(a.block(d.id, Actor.owner)), kind: BtnKind.danger)]),
              ],
            ),
          ],
          const CardTitle('الأجهزة'),
          ListCard(
            children: [
              for (final d in others)
                row(d, [
                  if (d.status == DeviceStatus.approved && !d.isOwner) button('حظر', () => n.set(a.block(d.id, Actor.owner)), kind: BtnKind.danger),
                  if (d.status == DeviceStatus.approved && d.isOwner) TagPill(tx('المالك', 'المالك')),
                  if (d.status == DeviceStatus.blocked) button(tx('فك الحظر', 'إلغاء الحظر'), () => approve(d)),
                ]),
            ],
          ),
          const CardTitle('قفل الحساب (على كل الأجهزة)'),
          ListCard(
            children: [
              for (final p in staff)
                ToggleRow(
                  key: ValueKey('lock$p'),
                  title: p,
                  subtitle: a.locked.containsKey(p) ? tx('مقفول — ما بيفتح من أي جهاز', 'مقفل — لا يفتح من أي جهاز') : tx('شغّال', 'يعمل'),
                  value: a.locked.containsKey(p),
                  onChanged: (v) => n.set(a.setLocked(p, v, Actor.owner)),
                ),
            ],
          ),
          PillButton(
            tx('شوف شاشة الجهاز الجديد', 'عرض شاشة الجهاز الجديد'),
            kind: BtnKind.ghost,
            block: true,
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (context) => DevicePendingView(onClose: () => Navigator.of(context).pop()))),
          ),
        ],
      ),
    );
  }
}

/// What a new device or browser sees until it is approved.
class DevicePendingView extends StatelessWidget {
  const DevicePendingView({super.key, required this.onClose});
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(Icons.hourglass_top_rounded, size: 52, color: c.primaryPress),
                  const SizedBox(height: 16),
                  Text(
                    'بانتظار الموافقة',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontFamily: AppFonts.heading, fontSize: 22, fontWeight: FontWeight.w700, color: c.value),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    tx('هاد جهاز أو متصفح جديد. بيفتح بعد ما يوافق صاحب المحل أو المطوّر.', 'هذا جهاز أو متصفح جديد. يفتح بعد موافقة صاحب المحل أو المطوّر.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: c.label, fontSize: 14, height: 1.7),
                  ),
                  const SizedBox(height: 22),
                  PillButton('رجوع', block: true, onPressed: onClose),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
