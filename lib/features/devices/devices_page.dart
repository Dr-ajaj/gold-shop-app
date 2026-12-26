import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/admin/admin_presence.dart' show presenceLastSeenAr;
import 'package:gold_shop_app/features/settings/widgets/kit.dart';
import 'package:material_ui/material_ui.dart';

/// Owner's page «الأجهزة»: devices waiting for approval, the known ones, and
/// locking an employee's account on every device.
class DevicesPage extends ConsumerStatefulWidget {
  const DevicesPage({super.key});

  @override
  ConsumerState<DevicesPage> createState() => _DevicesPageState();
}

class _DevicesPageState extends ConsumerState<DevicesPage> {
  ShopDevices? _data;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _run((s) => s.load(), first: true);
  }

  Future<void> _run(Future<ShopDevices> Function(DevicesService s) f, {bool first = false}) async {
    final svc = ref.read(dataBackendProvider).devices;
    if (svc == null || _busy) return;
    _busy = true;
    try {
      final d = await f(svc);
      if (!mounted) return;
      setState(() {
        _data = d;
        _error = null;
      });
      if (!first) ref.invalidate(shopDevicesProvider);
    } on DataException catch (e) {
      if (!mounted) return;
      first ? setState(() => _error = e.messageAr) : showToast(context, e.messageAr);
    } finally {
      _busy = false;
    }
  }

  Future<void> _signOutOthers() async {
    final ok = await confirmDialog(context, title: tr('تسجيل الخروج من كل الأجهزة'), message: tr('هل تريد تسجيل خروج كل الأجهزة ما عدا هذا الجهاز؟'), confirmLabel: tr('خروج'), danger: true);
    if (!ok) return;
    var done = false;
    await _run((s) async {
      final d = await s.signOutOthers();
      done = true;
      return d;
    });
    if (done && mounted) showToast(context, tr('تم تسجيل الخروج'));
  }

  @override
  Widget build(BuildContext context) {
    final a = _data;
    return SubPage(
      title: tr('الأجهزة'),
      child: a == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: _error == null
                    ? const CircularProgressIndicator()
                    : Column(children: [
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        PillButton(tr('إعادة المحاولة'), kind: BtnKind.ghost, onPressed: () => _run((s) => s.load(), first: true)),
                      ]),
              ),
            )
          : _body(context, a),
    );
  }

  Widget _body(BuildContext context, ShopDevices a) {
    final c = context.shop;
    final known = [for (final d in a.devices) if (d.status != DeviceStatus.pending) d];
    void decide(ShopDevice d, bool approve) => _run((s) => s.decide(d.id, approve: approve));

    Widget row(ShopDevice d, List<Widget> actions) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          IconBox(d.label.contains('Windows') || d.label.contains('ويندوز') ? Icons.computer_rounded : Icons.smartphone_rounded, soft: true),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(d.person, style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 16)),
                Text(d.label, style: TextStyle(fontSize: 12, color: c.label)),
                if (d.status == DeviceStatus.approved && d.lastSeen != null)
                  Text(
                    presenceOnline(d.lastSeen, DateTime.now()) ? tr('متصل الآن') : presenceLastSeenAr(d.lastSeen, DateTime.now()),
                    style: TextStyle(fontSize: 12, color: c.label),
                  ),
              ],
            ),
          ),
          for (final w in actions) Padding(padding: const EdgeInsetsDirectional.only(start: 8), child: w),
        ],
      ),
    );

    PillButton button(String label, VoidCallback onTap, {BtnKind kind = BtnKind.ghost, Key? key}) =>
        PillButton(label, key: key, size: BtnSize.xs, kind: kind, onPressed: onTap);

    final count = a.shopLimit == null ? '${a.approvedCount}' : tr('{0} من {1}', [a.approvedCount, a.shopLimit]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (a.waiting.isNotEmpty) ...[
          CardTitle(tr('بانتظار الموافقة')),
          ListCard(children: [
            for (final d in a.waiting)
              row(d, [
                button(tr('موافقة'), () => decide(d, true), kind: BtnKind.primary, key: ValueKey('approve${d.id}')),
                button(tr('رفض'), () => decide(d, false), kind: BtnKind.danger, key: ValueKey('refuse${d.id}')),
              ]),
          ]),
        ],
        CardTitle(tr('الأجهزة · {0}', [count])),
        ListCard(children: [
          for (final d in known)
            row(d, [
              if (d.byDeveloper)
                TagPill(tx('محظور من المطوّر', 'محظور من المطوّر'))
              else if (d.status == DeviceStatus.blocked)
                button(tx('فك الحظر', 'إلغاء الحظر'), () => decide(d, true), key: ValueKey('unblock${d.id}'))
              else if (d.current)
                TagPill(tx('هذا الجهاز', 'هذا الجهاز'))
              else
                button(tr('حظر'), () => decide(d, false), kind: BtnKind.danger, key: ValueKey('block${d.id}')),
            ]),
        ]),
        if (a.staff.isNotEmpty) ...[
          CardTitle(tr('قفل الحساب')),
          ListCard(children: [
            for (final p in a.staff)
              ToggleRow(
                key: ValueKey('lock${p.memberId}'),
                title: p.person,
                subtitle: p.byDeveloper
                    ? tx('مقفل من المطوّر', 'مقفل من المطوّر')
                    : p.locked
                    ? tx('مقفل', 'مقفل')
                    : tx('يعمل', 'يعمل'),
                value: p.locked,
                onChanged: p.byDeveloper ? null : (v) => _run((s) => s.lockMember(p.memberId, locked: v)),
              ),
          ]),
        ],
        const SizedBox(height: 16),
        PillButton(tr('تسجيل الخروج من كل الأجهزة'), key: const ValueKey('signOutAll'), kind: BtnKind.danger, block: true, onPressed: _signOutOthers),
      ],
    );
  }
}
