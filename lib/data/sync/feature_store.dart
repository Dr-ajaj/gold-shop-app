import 'dart:convert';

import 'package:gold_core/gold_core.dart' show tx, tr;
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
  Map<String, Map<String, int>> _limits = const {};
  Set<int> _karats = const {};
  Set<int>? _karatsEnabled;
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

  /// The most this shop may have of [what] in tool [key] (v162, for example
  /// `pieces` of «المعروضات»); null = no limit.
  int? limit(String key, String what) => _limits[key]?[what];

  /// Karats the whole shop sells or shows (v172), told only when limited.
  Set<int> get karatsInUse => _karats;

  /// Karats the hub lets the shop sell and show (v204); null = not told (an
  /// older server, no answer yet): the app then works as before.
  Set<int>? get karatsEnabled => _karatsEnabled;

  /// When the server last answered (device clock); null = never.
  DateTime? get fetchedAt => _fetchedAt;

  bool isOpen(String key) {
    if (_open.contains(key)) return true;
    if (_known?.contains(key) ?? false) return false;
    // A server older than v172 has no switch of its own for these two.
    final parent = Features.partOf[key];
    return parent != null ? isOpen(parent) : Features.defaultOpen.contains(key);
  }

  /// Every key open right now: [open] plus the default-open keys the server
  /// did not close.
  Set<String> get effective => {..._open, for (final k in Features.defaultOpen) if (isOpen(k)) k};

  Stream<Set<String>> watch() => _hub.watch(() => effective);

  /// The plan's employee limit and count.
  Stream<StaffQuota> watchStaff() => _hub.watch(() => StaffQuota(limit: _staffLimit, used: _staffUsed));

  static Set<String> _keys(Object? l) => {...((l as List?) ?? const []).whereType<String>()};
  static int? _int(Object? v) => v is num ? v.toInt() : null;

  static Map<String, Map<String, int>> _readLimits(Object? l) => {
    if (l is Map)
      for (final e in l.entries)
        if (e.value is Map) '${e.key}': {for (final x in (e.value as Map).entries) if (x.value is num) '${x.key}': (x.value as num).toInt()},
  };

  static Set<int> _readKarats(Object? l) => {if (l is List) for (final k in l) if (k is num) k.toInt()};

  /// Nothing readable, or an empty list, never locks everything.
  static Set<int>? _readEnabled(Object? l) => switch (_readKarats(l)) { final s when s.isEmpty => null, final s => s };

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
      _limits = _readLimits(j['limits']);
      _karats = _readKarats(j['karats']);
      _karatsEnabled = _readEnabled(j['karats_enabled']);
      _fetchedAt = DateTime.tryParse('${j['fetched_at']}');
      _hub.notify();
    } catch (_) {}
  }

  /// Tests / demo preview: open [keys] without a server answer.
  void openForDemo(Set<String> keys, {Map<String, Map<String, int>> limits = const {}}) {
    _open = {...keys};
    _limits = limits;
    _hub.notify();
  }

  /// A `my_features` answer: `{"open": [...], "known": [...], "staff":
  /// {"limit": n|null, "used": n}, ...}`. Anything unreadable is ignored (the
  /// last answer stays); `known` / `staff` / `limits` missing = an older server.
  Future<void> apply(Object? answer, {required DateTime now}) async {
    if (answer is! Map) return;
    final list = answer['open'];
    if (list is! List) return;
    _open = _keys(list);
    _known = answer['known'] is List ? _keys(answer['known']) : null;
    _readStaff(answer['staff']);
    _limits = _readLimits(answer['limits']);
    _karats = _readKarats(answer['karats']);
    _karatsEnabled = _readEnabled(answer['karats_enabled']);
    _fetchedAt = now;
    _hub.notify();
    await store.write(
      _key,
      jsonEncode({
        'open': _open.toList()..sort(),
        if (_known != null) 'known': _known!.toList()..sort(),
        if (answer['staff'] is Map) 'staff': {'limit': _staffLimit, 'used': _staffUsed},
        if (_limits.isNotEmpty) 'limits': _limits,
        if (_karats.isNotEmpty) 'karats': _karats.toList(),
        if (_karatsEnabled != null) 'karats_enabled': _karatsEnabled!.toList(),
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
    limit == null ? tx('وصلت لحد الموظفين بخطتك. لزيادة العدد كلّم المطوّر.', 'وصلت إلى الحد الأقصى للموظفين في خطتك. لزيادة العدد تواصل مع المطوّر.') : tx('وصلت لحد الموظفين بخطتك ($limit). لزيادة العدد كلّم المطوّر.', tr('وصلت إلى الحد الأقصى للموظفين في خطتك ({0}). لزيادة العدد تواصل مع المطوّر.', [limit]));

/// The server's `staff_limit_reached` (P0001) as the app's refusal.
DataException staffLimitError(int? limit) => DataException('staff_limit', staffLimitMessage(limit));

/// A server error that is the plan's employee limit.
bool isStaffLimitMessage(String? message) => message != null && message.contains('staff_limit_reached');

/// A limit of the shop (v162, v172): [what] is `pieces`, `categories`,
/// `designs`, `workshops` or `karats`.
String pieceLimitMessage(String? what, Object? limit) {
  final n = limit == null ? '' : ' ($limit)';
  return switch (what) {
    'categories' => tr('وصلت إلى الحد الأقصى للتصنيفات في نسختك{0}. اختر تصنيفاً مستخدماً، أو تواصل مع المطوّر لزيادة العدد.', [n]),
    'designs' => tr('وصلت إلى الحد الأقصى للأشكال في نسختك{0}. لزيادة العدد تواصل مع المطوّر.', [n]),
    'workshops' => tr('وصلت إلى الحد الأقصى للورش في نسختك{0}. لزيادة العدد تواصل مع المطوّر.', [n]),
    'branches' => tr('باقتك تسمح بعدد {0} من الأفرع', ['${limit ?? ''}']),
    'karats' => tr('وصلت إلى الحد الأقصى للعيارات في نسختك{0}. اختر عياراً مستخدماً، أو تواصل مع المطوّر لزيادة العدد.', [n]),
    _ => tr('وصلت إلى الحد الأقصى للقطع المعروضة في نسختك{0}. لزيادة العدد تواصل مع المطوّر.', [n]),
  };
}

/// A karat the hub has not opened for the shop (v204).
String get karatLockedMessage => tr('هذا العيار غير مفعّل لمحلك. اختر عياراً مفعّلاً، أو تواصل مع المطوّر لتفعيله.');

/// A server error that is a tool's limit (its hint says which one).
bool isFeatureLimitMessage(String? message) => message != null && message.contains('feature_limit_reached');

/// Feature keys (public.features). A tool is shown only when its key is open.
abstract final class Features {
  /// «حارس الغلط» (v184, default-open).
  static const entryGuard = 'entry_guard';

  /// «رسالة نهاية اليوم» (v184): closed until the server has it.
  static const daySummary = 'day_summary';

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

  /// «المعروضات» (v160, Saudi shops).
  static const displayPieces = 'display_pieces';

  /// Reading a piece's barcode (v163); needs [displayPieces] too.
  static const pieceBarcode = 'piece_barcode';

  /// «المسودات» (v160, Saudi shops).
  static const saleDrafts = 'sale_drafts';

  /// «المراسلة» (v179, Saudi shops): closed until opened from the hub.
  static const staffChat = 'staff_chat';

  /// «مراسلة الدعم مع الموظفين» (v182, Saudi shops): the developer may write
  /// to an employee, who then sees «الدعم الفني» in «المراسلة».
  static const supportStaff = 'support_staff';

  /// «ترجمة المحادثات» (v182): closed until opened from the hub; the button is
  /// hidden till then, and always where the device has no engine (only the web
  /// version has one).
  static const chatTranslate = 'chat_translate';

  /// «ضغط صور القطع» (v164, default-open): photos of «المعروضات» are saved
  /// as WebP. Closed = JPEG as before.
  static const photoWebp = 'photo_webp';

  /// The packages' locks (v172). Closed = nothing new is written and the
  /// screen is locked; what was saved stays and still counts.
  static const cashbox = 'cashbox';
  static const expenses = 'expenses';
  static const customers = 'customers';
  static const reports = 'reports';
  static const zakat = 'zakat';

  /// Sending invoices and statements.
  static const whatsapp = 'whatsapp';

  /// The e-invoice code on the invoice.
  static const zatca = 'zatca';

  /// «واجهة الجوال بالعرض» (v181, Saudi shops, default-open).
  static const landscape = 'phone_landscape';

  /// «اللغة» (v181, Saudi shops, default-open): English beside Arabic.
  static const language = 'app_language';

  /// «البيع بالصوت», «أسعار اليوم» and «البحث بالوزن» (v203, default-open).
  static const voiceSale = 'voice_sale';
  static const priceToday = 'price_today';
  static const weightSearch = 'weight_search';

  /// Only carries limits (`karats`).
  static const shopLimits = 'shop_limits';

  /// The diamond package's own tools (v187, Saudi shops): closed until the
  /// shop's package, or the hub, opens them.
  static const wealth = 'wealth';
  static const shield = 'shield';
  static const expertEye = 'expert_eye';
  static const opportunity = 'opportunity';
  static const vip = 'vip';
  static const showcase = 'showcase';
  static const album = 'album';
  static const stickers = 'stickers';
  static const pieceQr = 'piece_qr';
  static const seasons = 'seasons';
  static const diamond = {wealth, shield, expertEye, opportunity, vip, showcase, album, seasons};

  /// «الأفرع» (v188, Saudi shops): hidden, not locked, while closed (his word,
  /// 2026-12-27). The other two need it open.
  static const branches = 'branches';
  static const branchTransfer = 'branch_transfer';
  static const ownerPanel = 'owner_panel';

  /// «شاشة الأسعار» (v187, Saudi shops): open for every package.
  static const priceScreen = 'price_screen';

  /// Keys open unless the server knows them and keeps them closed.
  static const defaultOpen = {entryGuard, autoPrices, settingsTools, photoWebp, cashbox, expenses, customers, reports, zakat, whatsapp, zatca, landscape, language, voiceSale, priceToday, weightSearch};

  /// Follow another key on a server that does not know them.
  static const partOf = {cashbox: settingsTools, expenses: settingsTools};
}
