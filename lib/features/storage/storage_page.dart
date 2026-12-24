/// «مساحة السيرفر» (REFERENCE §21): how full the shop's server is, a full
/// backup (PDF + Excel + Word in one ZIP), the rolling cleanup of secondary
/// records and the full reset. Owner or developer.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/number_mask.dart' show maskedExportNote;
import 'package:gold_shop_app/data/data.dart';
import 'package:material_ui/material_ui.dart';

import '../export/export_assets.dart';
import '../export/file_delivery.dart';
import '../settings/domain/dates.dart';
import '../settings/widgets/kit.dart';
import 'backup_data.dart';
import 'backup_files.dart';
import 'device_backup_card.dart';
import 'storage_providers.dart';

/// Builds the full backup and hands the ZIP to the user. Never throws;
/// returns the line to show and whether a file went out.
Future<(String, bool)> downloadFullBackup(WidgetRef ref) async {
  if (NumMask.on) return (maskedExportNote, false);
  try {
    final shop = ref.read(shopConfigProvider);
    final data = await collectBackup(ref, shopName: shop.nameAr);
    final zip = await buildBackupZip(data, stem: shop.shopId.replaceAll('_', ''), assets: await ExportAssets.load(shop));
    final r = await ref.read(fileDeliveryProvider).deliver(bytes: zip.bytes, filename: zip.filename, mime: 'application/zip');
    return (r.message, !r.cancelled);
  } catch (e, st) {
    debugPrint('backup failed: $e\n$st');
    return (tx('حدث خطأ أثناء إنشاء النسخة الاحتياطية ($e)', 'حدث خطأ أثناء إنشاء النسخة الاحتياطية ($e)'), false);
  }
}

class StoragePage extends ConsumerStatefulWidget {
  const StoragePage({super.key});

  @override
  ConsumerState<StoragePage> createState() => _StoragePageState();
}

class _StoragePageState extends ConsumerState<StoragePage> {
  int _keepDays = 180;
  bool _busy = false;

  Future<void> _run(Future<String> Function() f) async {
    setState(() => _busy = true);
    try {
      final msg = await f();
      if (mounted) showToast(context, msg);
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    } finally {
      ref.invalidate(storageStatusProvider);
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _backup() => _run(() async => (await downloadFullBackup(ref)).$1);

  /// Before any delete: offer the full backup first (he chooses).
  Future<bool> _offerBackup() async {
    final want = await confirmDialog(
      context,
      title: 'قبل المسح',
      message: tx('ننصح بتنزيل نسخة احتياطية كاملة (ملف واحد يضم PDF و Excel و Word) قبل المسح. هل تريد تنزيلها الآن؟', 'ننصح بتنزيل نسخة احتياطية كاملة (ملف واحد يضم PDF و Excel و Word) قبل المسح. هل تريد تنزيلها الآن؟'),
      confirmLabel: tx('نزّل النسخة', 'تنزيل النسخة'),
    );
    if (!want) return true;
    setState(() => _busy = true);
    final (msg, ok) = await downloadFullBackup(ref);
    if (mounted) {
      setState(() => _busy = false);
      showToast(context, msg);
    }
    return ok || !mounted ? ok : await confirmDialog(context, title: tx('ما نزلت النسخة', 'لم يتم تنزيل النسخة'), message: tx('هل تريد متابعة المسح دون نسخة احتياطية؟', 'هل تريد متابعة المسح دون نسخة احتياطية؟'), confirmLabel: tx('كمّل', 'متابعة'), danger: true);
  }

  /// Only the developer's cleanup touches the activity log (v158).
  bool get _developer => ref.read(currentUserProvider)?.isDeveloper ?? false;

  Future<void> _prune() async {
    if (!await _offerBackup() || !mounted) return;
    final ok = await confirmDialog(
      context,
      title: 'تنظيف السجلات القديمة',
      message: !_developer
          ? tx('سيُمسح الأقدم من ${_keepLabel(_keepDays)} من سجلات الأسعار والدخول.\nلا يُمس سجل النشاط والمبيعات والزبائن والمستحقات والمخزون.', 'سيتم مسح ما هو أقدم من ${_keepLabel(_keepDays)} من سجلات الأسعار والدخول.\nسجل النشاط والمبيعات والعملاء والمستحقات والمخزون لن تتأثر.')
          : tx('سيُمسح الأقدم من ${_keepLabel(_keepDays)} من سجلات الأسعار والنشاط والدخول.\nلا تُمس المبيعات والزبائن والمستحقات والمخزون.', 'سيتم مسح ما هو أقدم من ${_keepLabel(_keepDays)} من سجلات الأسعار والنشاط والدخول.\nالمبيعات والعملاء والمستحقات والمخزون لن تتأثر.'),
      confirmLabel: tx('نظّف', 'تنظيف'),
      danger: true,
    );
    if (!ok) return;
    await _run(() async {
      final n = await ref.read(storageServiceProvider)!.prune(keepDays: _keepDays);
      return tx('مُسح ${fCount(n)} سجل قديم', 'تم مسح ${fCount(n)} سجل قديم');
    });
  }

  Future<void> _reset() async {
    if (!await _offerBackup() || !mounted) return;
    final first = await confirmDialog(
      context,
      title: 'تصفير كامل',
      message: tx('ستُمسح جميع المبيعات والمشتريات والزبائن والمستحقات والمصاريف والمخزون نهائياً.\nتبقى بيانات المحل والموظفين والإعدادات.', 'سيتم مسح جميع المبيعات والمشتريات والعملاء والمستحقات والمصروفات والمخزون نهائياً.\nتبقى بيانات المحل والموظفين والإعدادات كما هي.'),
      confirmLabel: 'متابعة',
      danger: true,
    );
    if (!first || !mounted) return;
    final second = await confirmDialog(
      context,
      title: tx('هل أنت متأكد؟', 'هل أنت متأكد؟'),
      message: tx('لا رجوع بعد التصفير. لا تُستعاد البيانات إلا من النسخة الاحتياطية.', 'لا يمكن التراجع بعد التصفير. لا تُستعاد البيانات إلا من النسخة الاحتياطية.'),
      confirmLabel: tx('صفّر البرنامج', 'تصفير التطبيق'),
      danger: true,
    );
    if (!second) return;
    await _run(() async {
      final n = await ref.read(storageServiceProvider)!.reset();
      return 'تم التصفير (${fCount(n)} سجل)';
    });
  }

  static String _keepLabel(int d) => switch (d) { 90 => '3 أشهر', 180 => '6 أشهر', _ => 'سنة' };

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final st = ref.watch(storageStatusProvider);
    final user = ref.watch(currentUserProvider);
    final isOwner = user != null && (user.isDeveloper || user.role == Role.owner);
    return SubPage(
      title: tx('مساحة السيرفر', 'مساحة الخادم'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShopCard(
            child: st.when(
              loading: () => const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
              error: (_, _) => const Text('تعذّر الاتصال بالسيرفر'),
              data: (s) => s == null
                  ? Text(tx('تعذّرت قراءة المساحة. تأكد من الاتصال ثم حاول مرة أخرى.', 'تعذّر قراءة المساحة. تأكد من الاتصال بالإنترنت ثم حاول مرة أخرى.'), style: TextStyle(color: c.label))
                  : _Usage(s),
            ),
          ),
          const SizedBox(height: 12),
          if (ref.watch(deviceBackupProvider) != null && !(user?.isDeveloper ?? false)) ...[
            const DeviceBackupCard(),
            const SizedBox(height: 12),
          ],
          ShopCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const CardTitle('نسخة احتياطية كاملة'),
                Text(tx('ملف واحد فيه كل التفاصيل بثلاث صيغ:', 'ملف واحد يضم جميع التفاصيل بثلاث صيغ:'), style: TextStyle(color: c.label, fontSize: 13)),
                Text('PDF · Excel · Word', textDirection: TextDirection.ltr, textAlign: TextAlign.end, style: TextStyle(color: c.value, fontSize: 13, fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                PillButton('تنزيل النسخة', key: const ValueKey('stBackup'), block: true, onPressed: _busy ? null : _backup),
              ],
            ),
          ),
          const SizedBox(height: 12),
          ShopCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const CardTitle('تنظيف السجلات القديمة'),
                Text(
                  !(user?.isDeveloper ?? false)
                      ? tx('يمسح الأقدم من سجلات الأسعار والدخول ويُبقي الأحدث. لا يُمس سجل النشاط والمبيعات والزبائن والمستحقات والمخزون.', 'يمسح الأقدم من سجلات الأسعار والدخول، ويُبقي الأحدث. سجل النشاط والمبيعات والعملاء والمستحقات والمخزون لن تتأثر.')
                      : tx('يمسح الأقدم من سجلات الأسعار والنشاط والدخول ويُبقي الأحدث. لا تُمس المبيعات والزبائن والمستحقات والمخزون.', 'يمسح الأقدم من سجلات الأسعار والنشاط والدخول، ويُبقي الأحدث. المبيعات والعملاء والمستحقات والمخزون لن تتأثر.'),
                  style: TextStyle(color: c.label, fontSize: 13),
                ),
                const SizedBox(height: 10),
                Text(tx('خلّي آخر:', 'الاحتفاظ بآخر:'), style: TextStyle(color: c.label, fontSize: 13)),
                const SizedBox(height: 6),
                Seg<int>(
                  key: const ValueKey('stKeep'),
                  options: const [(90, '3 أشهر'), (180, '6 أشهر'), (365, 'سنة')],
                  value: _keepDays,
                  onChanged: (v) => setState(() => _keepDays = v),
                ),
                const SizedBox(height: 10),
                PillButton(tx('نظّف الأقدم', 'تنظيف السجلات الأقدم'), key: const ValueKey('stPrune'), kind: BtnKind.ghost, block: true, onPressed: _busy || !isOwner ? null : _prune),
              ],
            ),
          ),
          const SizedBox(height: 12),
          ShopCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const CardTitle('تصفير كامل'),
                Text(tx('يعيد التطبيق فارغاً. للمالك فقط، وبعد تأكيدين.', 'يعيد التطبيق فارغاً. للمالك فقط، وبعد تأكيدين.'), style: TextStyle(color: c.label, fontSize: 13)),
                const SizedBox(height: 10),
                PillButton(tx('صفّر البرنامج', 'تصفير التطبيق'), key: const ValueKey('stReset'), kind: BtnKind.danger, block: true, onPressed: _busy || !isOwner ? null : _reset),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Usage extends StatelessWidget {
  const _Usage(this.s);
  final StorageStatus s;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final color = switch (s.level) { StorageLevel.critical => c.danger, StorageLevel.warn => c.primaryPress, StorageLevel.ok => c.primary };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CardTitle(tx('المساحة المستعملة', 'المساحة المستخدمة')),
        Row(
          children: [
            Text('${s.pct.toStringAsFixed(1)}%', textDirection: TextDirection.ltr, style: numberStyle(c, size: 28).copyWith(color: color)),
            const SizedBox(width: 12),
            Expanded(
              child: Text('${storageSize(s.usedBytes)} من ${storageSize(s.limitBytes)}',
                  textAlign: TextAlign.end, style: TextStyle(color: c.label, fontSize: 13)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            key: const ValueKey('stBar'),
            value: (s.pct / 100).clamp(0, 1),
            minHeight: 10,
            backgroundColor: c.soft,
            color: color,
          ),
        ),
        if (s.level != StorageLevel.ok) ...[
          const SizedBox(height: 8),
          Text(
            s.level == StorageLevel.critical
                ? tx('المساحة شبه ممتلئة. نزّل نسخة احتياطية ونظّف السجلات القديمة.', 'المساحة شبه ممتلئة. نزّل نسخة احتياطية ثم نظّف السجلات القديمة.')
                : tx('أوشكت المساحة على الامتلاء. ننصح بتنظيف السجلات القديمة.', 'أوشكت المساحة على الامتلاء. ننصح بتنظيف السجلات القديمة.'),
            style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 13),
          ),
        ],
        const SizedBox(height: 8),
        KvRow('سجلات ثانوية', storageSize(s.logsBytes)),
        KvRow('بيانات المحل', storageSize(s.dataBytes)),
        if (s.oldestLogAt != null) KvRow('أقدم سعر محفوظ', ymdOf(s.oldestLogAt!)),
      ],
    );
  }
}
