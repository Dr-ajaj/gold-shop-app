import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/settings/widgets/kit.dart';

import 'admin_password.dart';
import 'admin_providers.dart';

/// How often the «المتصلين» card asks again while it is on screen.
const presenceRefreshEvery = Duration(seconds: 60);

/// `آخر ظهور: قبل X دقيقة/ساعة/يوم` (or never).
String presenceLastSeenAr(DateTime? lastSeen, DateTime now) {
  if (lastSeen == null) return tr('لم يفتح التطبيق بعد');
  final d = now.difference(lastSeen);
  final String ago;
  if (d.inMinutes < 1) {
    ago = tr('أقل من دقيقة');
  } else if (d.inMinutes < 60) {
    ago = tr('{0} دقيقة', [d.inMinutes]);
  } else if (d.inHours < 24) {
    ago = tr('{0} ساعة', [d.inHours]);
  } else {
    ago = tr('{0} يوم', [d.inDays]);
  }
  return tr('آخر ظهور: قبل {0}', [ago]);
}

/// ويندوز / أندرويد / آيفون from the platform the app registered.
String presencePlatformAr(String? p) => switch (p?.toLowerCase()) {
  null || '' => '—',
  'windows' => 'ويندوز',
  'android' => 'أندرويد',
  'ios' => 'آيفون',
  'macos' => 'ماك',
  'web' => 'ويب',
  final o => o,
};

/// Version name of a known build, else `build N`.
String presenceVersion(int? build) => switch (build) {
  null || 0 => '—',
  13 => '1.2.9',
  14 => '1.3.0',
  final b => 'build $b',
};

/// Developer only («لوحة المطوّر»): who has the app open now and when the
/// others were last seen. Refreshes every [presenceRefreshEvery] while shown
/// (and the app is in the foreground).
class PresenceCard extends ConsumerStatefulWidget {
  const PresenceCard({super.key});

  @override
  ConsumerState<PresenceCard> createState() => _PresenceCardState();
}

class _PresenceCardState extends ConsumerState<PresenceCard> with WidgetsBindingObserver {
  Timer? _timer;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(presenceRefreshEvery, (_) {
      if (mounted && _foreground) ref.invalidate(adminPresenceProvider);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final was = _foreground;
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground && !was && mounted) ref.invalidate(adminPresenceProvider);
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final rows = ref.watch(adminPresenceProvider);
    final now = ref.watch(clockProvider).now();
    final online = rows.value?.where((e) => e.online).length;
    return ShopCard(
      key: const ValueKey('presenceCard'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardTitle(
            'المتصلين',
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (online != null) TagPill('$online متصل', key: const ValueKey('presenceCount'), kind: online > 0 ? TagKind.paid : TagKind.neutral),
                IconButton(
                  key: const ValueKey('presenceRefresh'),
                  tooltip: 'تحديث',
                  visualDensity: VisualDensity.compact,
                  onPressed: rows.isLoading ? null : () => ref.invalidate(adminPresenceProvider),
                  icon: Icon(Icons.refresh, color: c.primaryPress, size: 20),
                ),
              ],
            ),
          ),
          rows.when(
            skipLoadingOnRefresh: true,
            loading: () => const Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator())),
            error: (e, _) => Text(e is DataException ? e.messageAr : 'تعذّر الاتصال بالسيرفر', textAlign: TextAlign.center, style: TextStyle(color: c.danger)),
            data: (list) => list.isEmpty
                ? Text('لا توجد حسابات', key: const ValueKey('noPresence'), textAlign: TextAlign.center, style: TextStyle(color: c.label, fontSize: 13))
                : Column(
                    children: [
                      for (final (i, e) in list.indexed) ...[
                        if (i > 0) Divider(height: 1, thickness: .5, color: c.line),
                        _PresenceRow(e, now: now, key: ValueKey('pr_${e.email}')),
                      ],
                    ],
                  ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'يُبلّغ التطبيق المفتوح الخادم كل ~5 دقائق، فكلمة «متصل» تعني أن الخادم رآه خلال آخر 6 دقائق. تُحدَّث تلقائياً كل دقيقة.',
              style: TextStyle(fontSize: 12, color: c.label, height: 1.6),
            ),
          ),
        ],
      ),
    );
  }
}

class _PresenceRow extends StatelessWidget {
  const _PresenceRow(this.e, {super.key, required this.now});
  final PresenceEntry e;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final who = e.pending ? 'بانتظار الموافقة' : '${e.role!.labelAr}${e.shopName == null ? '' : ' · ${e.shopName}'}';
    final device = e.lastSeen == null ? null : '${presencePlatformAr(e.platform)} · ${presenceVersion(e.build)}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 10),
            child: Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(shape: BoxShape.circle, color: e.online ? c.ok : c.line),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e.email, textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w500)),
                Text(who, style: TextStyle(fontSize: 12, color: c.label)),
                if (device != null) Text(device, key: const ValueKey('presenceDevice'), style: TextStyle(fontSize: 12, color: c.label)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            e.online ? 'متصل الآن' : presenceLastSeenAr(e.lastSeen, now),
            style: TextStyle(fontSize: 12, color: e.online ? c.ok : c.label, fontWeight: e.online ? FontWeight.w600 : FontWeight.w400),
          ),
          // A pending account here is always confirmed; a member's state is unknown.
          if (e.userId != null) AdminAccountMenu(userId: e.userId!, email: e.email, confirmed: e.pending ? true : null),
        ],
      ),
    );
  }
}
