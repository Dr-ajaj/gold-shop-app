import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/settings/widgets/kit.dart';

import 'admin_providers.dart';

enum _Kind { all, denied, success }

/// Sign-in log with filters; denied attempts are highlighted.
class AuthEventsSection extends ConsumerStatefulWidget {
  const AuthEventsSection({super.key});

  @override
  ConsumerState<AuthEventsSection> createState() => _AuthEventsSectionState();
}

class _AuthEventsSectionState extends ConsumerState<AuthEventsSection> {
  _Kind _kind = _Kind.all;
  int? _days = 7;
  String _email = '';
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  AuthEventFilter get _filter => AuthEventFilter(email: _email, deniedOnly: _kind == _Kind.denied, successOnly: _kind == _Kind.success, sinceDays: _days);

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final events = ref.watch(adminAuthEventsProvider(_filter));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Seg<_Kind>(
          key: const ValueKey('evKind'),
          options: const [(_Kind.all, 'الكل'), (_Kind.denied, 'المرفوضة'), (_Kind.success, 'الناجحة')],
          value: _kind,
          onChanged: (k) => setState(() => _kind = k),
        ),
        const SizedBox(height: 10),
        Seg<int?>(
          key: const ValueKey('evDays'),
          small: true,
          options: const [(1, 'اليوم'), (7, 'أسبوع'), (30, 'شهر'), (null, 'الكل')],
          value: _days,
          onChanged: (d) => setState(() => _days = d),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('evSearch'),
          controller: _search,
          textDirection: TextDirection.ltr,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(labelText: 'بحث بالإيميل', prefixIcon: Icon(Icons.search), floatingLabelBehavior: FloatingLabelBehavior.always),
          onSubmitted: (v) => setState(() => _email = v.trim()),
          onChanged: (v) {
            if (v.isEmpty) setState(() => _email = '');
          },
        ),
        const SizedBox(height: 12),
        events.when(
          loading: () => const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator())),
          error: (e, _) => ShopCard(child: Text(e is DataException ? e.messageAr : 'تعذّر الاتصال بالسيرفر', textAlign: TextAlign.center, style: TextStyle(color: c.danger))),
          data: (list) {
            if (list.isEmpty) {
              return ShopCard(child: Text('لا توجد محاولات دخول في هذه الفترة', key: const ValueKey('evEmpty'), textAlign: TextAlign.center, style: TextStyle(color: c.label)));
            }
            final denied = list.where((e) => e.outcome.denied).length;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('${list.length} محاولة · $denied مرفوضة', style: TextStyle(fontSize: 12, color: c.label)),
                ),
                ListCard(children: [for (final e in list) _EventRow(e)]),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _EventRow extends StatelessWidget {
  const _EventRow(this.e);
  final AuthEvent e;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final denied = e.outcome.denied;
    final device = [e.platform, e.device].where((s) => s.isNotEmpty).join(' ');
    return Container(
      key: ValueKey(denied ? 'evDenied_${e.id}' : 'ev_${e.id}'),
      color: denied ? c.danger.withValues(alpha: .08) : null,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(denied ? Icons.gpp_bad_outlined : Icons.login_rounded, size: 20, color: denied ? c.danger : c.ok),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e.email.isEmpty ? '—' : e.email, textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w500)),
                const SizedBox(height: 2),
                Text(
                  [e.outcomeAr, e.providerAr, if (e.developer) 'مطوّر', if (device.isNotEmpty) device, if (e.appVersion.isNotEmpty) 'v${e.appVersion}'].join(' · '),
                  style: TextStyle(fontSize: 12, color: denied ? c.danger : c.label, height: 1.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(adminDateTime(e.at), textDirection: TextDirection.ltr, style: TextStyle(fontSize: 11, color: c.label)),
        ],
      ),
    );
  }
}
