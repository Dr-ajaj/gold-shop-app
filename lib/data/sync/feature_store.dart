import 'dart:convert';

import 'package:gold_core/gold_core.dart' show tx;
import '../models/common.dart';
import '../watch.dart';
import 'sync_queue.dart';

/// «مفاتيح الأدوات» (v145, REFERENCE §26): the new tools open for this
/// device's shop. Last server answer (`my_features`), persisted under
/// `features` so it holds offline. Default: nothing open, so every new tool
/// stays locked and hidden until the server says otherwise.
///
/// Plans (v148): [Features.defaultOpen] keys cover things the app always had
/// (automatic prices, the settings tools). Those stay open UNLESS the last
/// answer's `known` lists the key and `open` does not — so no answer yet, an
/// older server without `known`, or the demo keep them open. The answer also
/// carries the shop's employee limit (`staff`).
///
/// Offline the app keeps working on the last answer; the existing
/// [WriteLock] (10 days, clock guard) stops data entry when the device has
/// not reached the server for too long, and the next answer applies every
/// change at once.
class FeatureStore {
  FeatureStore(this.store);

  /// In-memory store (demo / tests).
  FeatureStore.memory() : store = MemoryStore();

  final KeyValueStore store;
  static const _key = 'features';

  Set<String> _open = const {};
  Set<String>? _known;
  int? _staffLimit, _staffUsed;
  DateTime? _fetchedAt;
  final _hub = ChangeHub();

  /// Keys the server listed in `open` (raw answer).
  Set<String> get open => _open;

  /// Every feature key the server has (`known`); null = not told (no
  /// answer yet, or a server older than v148).
  Set<String>? get known => _known;

  /// Employee limit of the shop's plan; null = no limit (or not told).
  int? get staffLimit => _staffLimit;

  /// Active non-owner members the server counted; null = not told.
  int? get staffUsed => _staffUsed;

  /// When the server last answered (device clock); null = never.
  DateTime? get fetchedAt => _fetchedAt;

  bool isOpen(String key) =>
      _open.contains(key) || (Features.defaultOpen.contains(key) && !(_known?.contains(key) ?? false));

  /// Every key open right now: [open] plus the default-open keys the server
  /// did not close.
  Set<String> get effective => {..._open, for (final k in Features.defaultOpen) if (isOpen(k)) k};

  Stream<Set<String>> watch() => _hub.watch(() => effective);

  /// The plan's employee limit and count.
  Stream<StaffQuota> watchStaff() => _hub.watch(() => StaffQuota(limit: _staffLimit, used: _staffUsed));

  static Set<String> _keys(Object? l) => {...((l as List?) ?? const []).whereType<String>()};
  static int? _int(Object? v) => v is num ? v.toInt() : null;

  void _readStaff(Object? staff) {
    if (staff is Map) {
      _staffLimit = _int(staff['limit']);
      _staffUsed = _int(staff['used']);
    } else {
      _staffLimit = null;
      _staffUsed = null;
    }
  }

  Future<void> load() async {
    final raw = await store.read(_key);
    if (raw == null) return;
    try {
      final j = (jsonDecode(raw) as Map).cast<String, Object?>();
      _open = _keys(j['open']);
      _known = j['known'] is List ? _keys(j['known']) : null;
      _readStaff(j['staff']);
      _fetchedAt = DateTime.tryParse('${j['fetched_at']}');
      _hub.notify();
    } catch (_) {}
  }

  /// Tests / demo preview: open [keys] without a server answer.
  void openForDemo(Set<String> keys) {
    _open = {...keys};
    _hub.notify();
  }

  /// A `my_features` answer: `{"open": [...], "known": [...], "staff":
  /// {"limit": n|null, "used": n}, ...}`. Anything unreadable is ignored (the
  /// last answer stays); `known` / `staff` missing = an older server.
  Future<void> apply(Object? answer, {required DateTime now}) async {
    if (answer is! Map) return;
    final list = answer['open'];
    if (list is! List) return;
    _open = _keys(list);
    _known = answer['known'] is List ? _keys(answer['known']) : null;
    _readStaff(answer['staff']);
    _fetchedAt = now;
    _hub.notify();
    await store.write(
      _key,
      jsonEncode({
        'open': _open.toList()..sort(),
        if (_known != null) 'known': _known!.toList()..sort(),
        if (answer['staff'] is Map) 'staff': {'limit': _staffLimit, 'used': _staffUsed},
        'fetched_at': now.toUtc().toIso8601String(),
      }),
    );
  }
}

/// The plan's employee limit (`my_features().staff`).
class StaffQuota {
  const StaffQuota({this.limit, this.used});

  /// null = no limit.
  final int? limit;

  /// Active non-owner members (server count); null = not told.
  final int? used;

  /// Adding / approving / activating one more employee is over the plan.
  bool get full => limit != null && (used ?? 0) >= limit!;

  @override
  bool operator ==(Object other) => other is StaffQuota && other.limit == limit && other.used == used;
  @override
  int get hashCode => Object.hash(limit, used);
}

/// «وصلت لحد الموظفين بخطتك (N). لزيادة العدد كلّم المطوّر.»
String staffLimitMessage(int? limit) =>
    limit == null ? tx('وصلت لحد الموظفين بخطتك. لزيادة العدد كلّم المطوّر.', 'وصلت إلى الحد الأقصى للموظفين في خطتك. لزيادة العدد تواصل مع المطوّر.') : tx('وصلت لحد الموظفين بخطتك ($limit). لزيادة العدد كلّم المطوّر.', 'وصلت إلى الحد الأقصى للموظفين في خطتك ($limit). لزيادة العدد تواصل مع المطوّر.');

/// The server's `staff_limit_reached` (P0001) as the app's refusal.
DataException staffLimitError(int? limit) => DataException('staff_limit', staffLimitMessage(limit));

/// A server error that is the plan's employee limit.
bool isStaffLimitMessage(String? message) => message != null && message.contains('staff_limit_reached');

/// Feature keys (public.features). A tool is shown only when its key is open.
abstract final class Features {
  static const scrap = 'scrap';
  static const workshop = 'workshop';
  static const customOrders = 'custom_orders';
  static const repairs = 'repairs';
  static const priceAlerts = 'price_alerts';

  /// «تحديث الأسعار التلقائي» (v148, default-open).
  static const autoPrices = 'auto_prices';

  /// «أدوات الإعدادات»: المخزون، المصاريف، إغلاق الصندوق، سجل النشاط
  /// (v148, default-open).
  static const settingsTools = 'settings_tools';

  /// «تأكيد حسابات الموظفين» (v151): the owner confirms a staff sign-up
  /// whose e-mail never got confirmed. Closed until the server knows it.
  static const staffConfirm = 'staff_confirm';

  /// «البيع بالصوت», «أسعار اليوم» and «البحث بالوزن» (default-open).
  static const voiceSale = 'voice_sale';
  static const priceToday = 'price_today';
  static const weightSearch = 'weight_search';

  /// «قيمة ذهبك الآن», «ذهب التعويض», «القطع الراكدة», «دراسة الجدوى»
  /// (default-open in this shop).
  static const wealth = 'wealth';
  static const shield = 'shield';
  static const expertEye = 'expert_eye';
  static const seasons = 'seasons';

  /// Need the server (dardahab tools SQL): closed until it knows them.
  static const vip = 'vip';
  static const opportunity = 'opportunity';
  static const daySummary = 'day_summary';

  /// «المعروضات» of a real shop (v180): closed until the server knows it.
  static const displayPieces = 'display_pieces';
  static const showcase = 'showcase';
  static const album = 'album';

  /// Keys open unless the server knows them and keeps them closed.
  static const defaultOpen = {autoPrices, settingsTools, voiceSale, priceToday, weightSearch, wealth, shield, expertEye, seasons};
}
