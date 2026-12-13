/// «تقارير الأعطال» wire (§24 stage 2): sends to the developer's hub through
/// `public.report_crashes` with the hub's public key (like `shop_gate`).
library;

import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import 'crash_report.dart';

class HubCrashSink implements CrashSink {
  HubCrashSink(this.hub);
  final sb.SupabaseClient hub;
  @override
  Future<void> send(String shopId, List<CrashReport> reports) async {
    await hub
        .rpc('report_crashes', params: {'p_shop_id': shopId, 'p_reports': [for (final r in reports) r.toJson()]})
        .timeout(const Duration(seconds: 20));
  }
}
