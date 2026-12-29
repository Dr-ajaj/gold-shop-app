/// «مساحة السيرفر» (REFERENCE §21): how full the shop's server is, a full
/// backup (PDF + Excel + Word in one ZIP), the rolling cleanup of secondary
/// records and the full reset. Owner or developer; on the Saudi base the
/// full reset is the developer's alone (v202), Dar Dahab keeps it for the owner.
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

/// Builds the full backup and hands the ZIP to the user: PDF, Excel, Word and,
/// where the daily copy is on, a fresh encrypted copy that a restore reads.
/// Never throws; returns the line to show and whether a file went out.
Future<(String, bool)> downloadFullBackup(WidgetRef ref) async {
  if (NumMask.on) return (maskedExportNote, false);
  try {
    final shop = ref.read(shopConfigProvider);
    final data = await Terms.inArabic(() => collectBackup(ref, shopName: shop.nameAr));
    final device = (ref.read(currentUserProvider)?.isDeveloper ?? false) ? null : ref.read(deviceBackupProvider);
    final on = device != null && (await device.status()).enabled;
    // Not fresh (nothing synced since the app opened) = left out, and said so.
    final restore = on && await device.run(force: true) ? await device.read((await device.copies()).first.name) : null;
    final zip = await Terms.inArabic(() async => buildBackupZip(data, stem: shop.shopId.replaceAll('_', ''), assets: await ExportAssets.load(shop), restore: restore));
    final r = await ref.read(fileDeliveryProvider).deliver(bytes: zip.bytes, filename: zip.filename, mime: 'application/zip');
    if (!r.cancelled && restore != null) await device!.markExported();
    if (!r.cancelled && on && restore == null) return (tr('{0}\nدون ملف الاسترجاع: لم تكتمل المزامنة بعد.', [deliveryText(r.message)]), true);
    return (deliveryText(r.message), !r.cancelled);
  } catch (e, st) {
    debugPrint('backup failed: $e\n$st');
    return (tx('حدث خطأ أثناء إنشاء النسخة الاحتياطية ($e)', tr('حدث خطأ أثناء إنشاء النسخة الاحتياطية ({0})', [e])), false);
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

  /// Before any delete: offer the full backup first (he chooses).
  Future<bool> _offerBackup() async {
    final want = await confirmDialog(
      context,
      title: tr('قبل المسح'),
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
      title: tr('تنظيف السجلات القديمة'),
      message: !_developer
          ? tr('سيتم مسح ما هو أقدم من {0} من سجلات الأسعار والدخول.\nسجل النشاط والمبيعات والعملاء والمستحقات والمخزون لن تتأثر.', [_keepLabel(_keepDays)])
          : tr('سيتم مسح ما هو أقدم من {0} من سجلات الأسعار والنشاط والدخول.\nالمبيعات والعملاء والمستحقات والمخزون لن تتأثر.', [_keepLabel(_keepDays)]),
      confirmLabel: tr('تنظيف'),
      danger: true,
    );
    if (!ok) return;
    await _run(() async {
      final n = await ref.read(storageServiceProvider)!.prune(keepDays: _keepDays);
      return tr('تم مسح {0} سجل قديم', [fCount(n)]);
    });
  }

  Future<void> _reset() async {
    if (!await _offerBackup() || !mounted) return;
    final first = await confirmDialog(
      context,
      title: tr('تصفير كامل'),
      message: tx('ستُمسح جميع المبيعات والمشتريات والزبائن والمستحقات والمصاريف والمخزون نهائياً.\nتبقى بيانات المحل والموظفين والإعدادات.', 'سيتم مسح جميع المبيعات والمشتريات والعملاء والمستحقات والمصروفات والمخزون نهائياً.\nتبقى بيانات المحل والموظفين والإعدادات كما هي.'),
      confirmLabel: tr('متابعة'),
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
      return tr('تم التصفير ({0} سجل)', [fCount(n)]);
    });
  }

  static String _keepLabel(int d) => switch (d) { 90 => tr('3 أشهر'), 180 => tr('6 أشهر'), _ => tr('سنة') };

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final st = ref.watch(storageStatusProvider);
    final user = ref.watch(currentUserProvider);
    final isOwner = user != null && (user.isDeveloper || user.role == Role.owner);
    // Saudi base: «تصفير كامل» is hidden from the shop's people, the owner too.
    final showReset = !HomeShop.saudi || (user?.isDeveloper ?? false);
    return SubPage(
      title: tx('مساحة السيرفر', 'مساحة الخادم'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShopCard(
            child: st.when(
              loading: () => const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
              error: (_, _) => Text(tr('تعذّر الاتصال بالسيرفر')),
              data: (s) => s == null
                  ? Text(tx('تعذّرت قراءة المساحة. تأكد من الاتصال ثم حاول مرة أخرى.', 'تعذّر قراءة المساحة. تأكد من الاتصال بالإنترنت ثم حاول مرة أخرى.'), style: TextStyle(color: c.label))
                  : _Usage(s),
            ),
          ),
          const SizedBox(height: 12),
          BackupCard(download: () async => (await downloadFullBackup(ref)).$1, device: (user?.isDeveloper ?? false) ? null : ref.watch(deviceBackupProvider)),
          const SizedBox(height: 12),
          ShopCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CardTitle(tr('تنظيف السجلات القديمة')),
                Text(
                  !(user?.isDeveloper ?? false)
                      ? tr('يمسح الأقدم من سجلات الأسعار والدخول، ويُبقي الأحدث. سجل النشاط والمبيعات والعملاء والمستحقات والمخزون لن تتأثر.')
                      : tr('يمسح الأقدم من سجلات الأسعار والنشاط والدخول، ويُبقي الأحدث. المبيعات والعملاء والمستحقات والمخزون لن تتأثر.'),
                  style: TextStyle(color: c.label, fontSize: 13),
                ),
                const SizedBox(height: 10),
                Text(tr('الاحتفاظ بآخر:'), style: TextStyle(color: c.label, fontSize: 13)),
                const SizedBox(height: 6),
                Seg<int>(
                  key: const ValueKey('stKeep'),
                  options: [(90, tr('3 أشهر')), (180, tr('6 أشهر')), (365, tr('سنة'))],
                  value: _keepDays,
                  onChanged: (v) => setState(() => _keepDays = v),
                ),
                const SizedBox(height: 10),
                PillButton(tr('تنظيف السجلات الأقدم'), key: const ValueKey('stPrune'), kind: BtnKind.ghost, block: true, onPressed: _busy || !isOwner ? null : _prune),
              ],
            ),
          ),
          if (showReset) ...[
            const SizedBox(height: 12),
            ShopCard(
              key: const ValueKey('stResetCard'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CardTitle(tr('تصفير كامل')),
                  Text(
                    HomeShop.saudi ? tr('يعيد التطبيق فارغاً. للمطوّر فقط، وبعد تأكيدين.') : tx('يعيد التطبيق فارغاً. للمالك فقط، وبعد تأكيدين.', 'يعيد التطبيق فارغاً. للمالك فقط، وبعد تأكيدين.'),
                    style: TextStyle(color: c.label, fontSize: 13),
                  ),
                  const SizedBox(height: 10),
                  PillButton(tx('صفّر البرنامج', 'تصفير التطبيق'), key: const ValueKey('stReset'), kind: BtnKind.danger, block: true, onPressed: _busy || !isOwner ? null : _reset),
                ],
              ),
            ),
          ],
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
              child: Text(tr('{0} من {1}', [storageSize(s.usedBytes), storageSize(s.limitBytes)]),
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
        KvRow(tr('سجلات ثانوية'), storageSize(s.logsBytes)),
        KvRow(tr('بيانات المحل'), storageSize(s.dataBytes)),
        if (s.oldestLogAt != null) KvRow(tr('أقدم سعر محفوظ'), ymdOf(s.oldestLogAt!)),
      ],
    );
  }
}
