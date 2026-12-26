import 'package:gold_core/gold_core.dart' show tr;
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../day_summary/day_summary.dart';
import '../models/common.dart';
import 'supabase_backend.dart';

/// `day_summary_get` / `day_summary_set` (v184), owner only.
class SupabaseDaySummary implements DaySummaryService {
  SupabaseDaySummary(this.b);
  final SupabaseBackend b;

  @override
  Future<DaySummaryPrefs> read() => _call('day_summary_get', const {});

  @override
  Future<DaySummaryPrefs> save(bool enabled, int hour) => _call('day_summary_set', {'p_enabled': enabled, 'p_hour': hour});

  Future<DaySummaryPrefs> _call(String fn, Map<String, Object?> more) async {
    final shop = b.shopId;
    if (shop == null) throw DataException.permission;
    try {
      final r = (await b.client.rpc(fn, params: {'p_shop': shop, ...more}) as Map).cast<String, Object?>();
      return (enabled: r['enabled'] == true, hour: (r['hour'] as num).toInt());
    } on sb.PostgrestException catch (e) {
      throw switch (e.code) {
        '42501' => DataException.permission,
        'PGRST202' || '42883' => DataException('server', tr('الخدمة لم تُفعَّل على الخادم بعد')),
        _ => DataException('server', e.message),
      };
    } on DataException {
      rethrow;
    } catch (_) {
      throw DataException('offline', tr('تعذّر الاتصال، حاول لاحقاً'));
    }
  }
}
