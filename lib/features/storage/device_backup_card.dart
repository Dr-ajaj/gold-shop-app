/// «النسخة اليومية على الجهاز»: turn it on with a recovery password, see the
/// kept copies, check one opens, and save a copy outside the app.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/backup/backup_crypto.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:material_ui/material_ui.dart';

import '../export/file_delivery.dart';
import '../settings/widgets/kit.dart';

String _when(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}  ${two(d.hour)}:${two(d.minute)}';
}

/// Asks for a saved file; null = nothing chosen.
final backupFilePickProvider = Provider<Future<Uint8List?> Function()>((ref) => () async => (await openFile())?.readAsBytes());

class DeviceBackupCard extends ConsumerStatefulWidget {
  const DeviceBackupCard({super.key});

  @override
  ConsumerState<DeviceBackupCard> createState() => _DeviceBackupCardState();
}

class _DeviceBackupCardState extends ConsumerState<DeviceBackupCard> {
  BackupStatus? _status;
  bool _busy = false;

  DeviceBackup get _backup => ref.read(deviceBackupProvider)!;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await _backup.status();
    if (mounted) setState(() => _status = s);
  }

  Future<void> _run(Future<String?> Function() f) async {
    setState(() => _busy = true);
    String? msg;
    try {
      msg = await f();
    } on DataException catch (e) {
      msg = e.messageAr;
    } catch (_) {
      msg = tx('حدث خطأ، ولم تُمس النسخ القديمة', 'حدث خطأ، لم تتأثر النسخ السابقة');
    }
    await _load();
    if (!mounted) return;
    setState(() => _busy = false);
    if (msg != null) showToast(context, msg);
  }

  Future<void> _enable() async {
    final pass = await _askPassword(context, isNew: true);
    if (pass == null) return;
    await _run(
      () async => await _backup.enable(pass)
          ? tx('فُعّلت النسخة اليومية ✓', 'تم تفعيل النسخة اليومية ✓')
          : tx('حُفظت كلمة السر. تُكتب النسخة بعد أول مزامنة.', 'تم حفظ كلمة السر. ستُكتب النسخة بعد أول مزامنة.'),
    );
  }

  /// Saves the newest copy outside the app (share sheet / download).
  Future<void> _export(BackupCopy copy) => _run(() async {
    final file = await _backup.read(copy.name);
    if (file == null) return tx('النسخة غير موجودة', 'النسخة غير موجودة');
    final r = await ref.read(fileDeliveryProvider).deliver(bytes: utf8.encode(file), filename: 'backup-${_when(copy.at).substring(0, 10)}.gsbackup', mime: 'application/octet-stream');
    if (!r.cancelled) await _backup.markExported();
    return r.message;
  });

  /// Opens a copy with the password and shows what is inside.
  Future<void> _check(BackupCopy copy) async {
    final file = await _backup.read(copy.name);
    if (file == null || !mounted) return;
    final o = await _open(file);
    if (o != null && mounted) await _contents(o, false, title: tx('النسخة سليمة ✓', 'النسخة سليمة ✓'));
  }

  /// Where the copy comes from: the days kept on this device, or a saved file.
  Future<void> _restore() async {
    final d = _backup, copies = _status?.copies ?? const <BackupCopy>[];
    var from = 'file';
    if (copies.isNotEmpty) {
      final r = await showShopSheet<String>(
        context,
        (ctx) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetTitle('اختر النسخة'),
            ListCard(children: [ListRow(key: const ValueKey('bkFromFile'), leading: const IconBox(Icons.folder_open_outlined), title: 'ملف محفوظ', onTap: () => Navigator.pop(ctx, 'file'))]),
            ListCard(
              children: [
                for (final c in copies)
                  ListRow(key: ValueKey('bkFrom_${c.name}'), leading: const IconBox(Icons.history, soft: true), title: _when(c.at), onTap: () => Navigator.pop(ctx, c.name)),
              ],
            ),
          ],
        ),
      );
      if (r == null || !mounted) return;
      from = r;
    }
    String? text;
    if (from == 'file') {
      final bytes = await ref.read(backupFilePickProvider)();
      if (bytes == null || !mounted) return;
      text = utf8.decode(bytes, allowMalformed: true);
    } else {
      text = await d.read(from);
    }
    if (!mounted) return;
    if (text == null) return showToast(context, 'لا توجد في هذا الملف نسخة للاسترجاع');
    final o = await _open(text);
    if (o == null || !mounted) return;
    final restore = ref.read(shopRestoreProvider);
    final can = restore?.available() ?? false;
    if (!await _contents(o, can) || !can || !mounted) return;
    await _run(() async {
      await restore!.run(o);
      return 'تم استرجاع البيانات ✓';
    });
  }

  /// Opens a copy with the password; says why when it does not open.
  Future<OpenedBackup?> _open(String file) async {
    final pass = await _askPassword(context, isNew: false);
    if (pass == null) return null;
    OpenedBackup? opened;
    await _run(() async {
      try {
        opened = await openBackup(file, pass);
        return null;
      } on BackupException catch (e) {
        return switch (e.error) {
          BackupError.wrongPassword => 'كلمة السر غير صحيحة',
          BackupError.notABackup => 'لا توجد في هذا الملف نسخة للاسترجاع',
          BackupError.damaged => 'هذه النسخة تالفة',
        };
      }
    });
    return mounted ? opened : null;
  }

  /// Shows what is inside a copy. True = put it back.
  Future<bool> _contents(OpenedBackup o, bool can, {String? title}) async {
    final c = context.shop;
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(title ?? 'محتوى النسخة', style: const TextStyle(fontFamily: AppFonts.heading, fontSize: 18)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KvRow('تاريخ النسخة', _when(o.at.toLocal())),
            for (final (label, table) in [
              ('المبيعات', 'sales'),
              ('المشتريات', 'purchases'),
              ('الزبائن', 'customers'),
              ('المصاريف', 'expenses'),
              ('المستحقات', 'customer_debts'),
              ('إغلاقات الصندوق', 'cash_closes'),
            ])
              KvRow(label, '${o.count(table)}'),
            if (!can && title == null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('الاسترجاع متاح لمحل فارغ فقط، حتى لا تختلط البيانات.', style: TextStyle(color: c.label, fontSize: 13)),
              ),
          ],
        ),
        actions: [
          if (!can)
            PillButton('تمام', block: true, size: BtnSize.sm, onPressed: () => Navigator.pop(ctx, false))
          else
            Row(
              children: [
                Expanded(child: PillButton('إلغاء', kind: BtnKind.ghost, size: BtnSize.sm, onPressed: () => Navigator.pop(ctx, false))),
                const SizedBox(width: 10),
                Expanded(child: PillButton('استرجاع', key: const ValueKey('bkRestoreOk'), size: BtnSize.sm, onPressed: () => Navigator.pop(ctx, true))),
              ],
            ),
        ],
      ),
    );
    return r ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final s = _status;
    final note = TextStyle(color: c.label, fontSize: 13);
    return ShopCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardTitle('النسخة اليومية على الجهاز'),
          Text(
            tx('تُحفظ نسخة مشفّرة من بيانات المحل تلقائياً على هذا الجهاز كل يوم، ونحتفظ بآخر 7 أيام.', 'نسخة مشفرة من بيانات المحل تُحفظ تلقائياً على هذا الجهاز كل يوم، ونحتفظ بآخر 7 أيام.'),
            style: note,
          ),
          const SizedBox(height: 10),
          if (s == null)
            const Center(child: CircularProgressIndicator())
          else if (!s.enabled) ...[
            PillButton('تشغيل النسخة اليومية', key: const ValueKey('bkEnable'), block: true, onPressed: _busy ? null : _enable),
          ] else ...[
            KvRow('آخر نسخة', s.copies.isEmpty ? '—' : _when(s.copies.first.at)),
            KvRow('النسخ المحفوظة', '${s.copies.length}'),
            KvRow('آخر حفظ كملف', s.lastExport == null ? '—' : _when(s.lastExport!)),
            if (s.exportDue(DateTime.now())) ...[
              const SizedBox(height: 8),
              Text(
                tx('احفظ نسخة خارج التطبيق: إذا حُذف التطبيق أو تعطّل الجهاز ضاعت النسخ معه.', 'احفظ نسخة خارج التطبيق: إذا حُذف التطبيق أو تعطّل الجهاز فُقدت النسخ معه.'),
                style: TextStyle(color: c.primaryPress, fontSize: 13, fontWeight: FontWeight.w700),
              ),
            ],
            if (s.copies.isNotEmpty) ...[
              const SizedBox(height: 10),
              PillButton('احفظ النسخة', key: const ValueKey('bkExport'), block: true, onPressed: _busy ? null : () => _export(s.copies.first)),
              const SizedBox(height: 8),
              PillButton('افحص النسخة', key: const ValueKey('bkCheck'), kind: BtnKind.ghost, block: true, onPressed: _busy ? null : () => _check(s.copies.first)),
            ],
            const SizedBox(height: 8),
            PillButton('تغيير كلمة سر الاسترجاع', key: const ValueKey('bkPassword'), kind: BtnKind.ghost, block: true, onPressed: _busy ? null : _enable),
          ],
          if (s != null) ...[
            const SizedBox(height: 8),
            PillButton('استرجاع نسخة', key: const ValueKey('bkRestore'), kind: BtnKind.ghost, block: true, onPressed: _busy ? null : _restore),
          ],
        ],
      ),
    );
  }
}

Future<String?> _askPassword(BuildContext context, {required bool isNew}) => showDialog<String>(
  context: context,
  builder: (_) => _PasswordDialog(isNew: isNew),
);

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.isNew});
  final bool isNew;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _a = TextEditingController(), _b = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  void _ok() {
    final p = _a.text;
    final e = !widget.isNew
        ? null
        : p.length < 8
        ? tx('يلزم 8 خانات على الأقل', 'يجب ألا تقل عن 8 خانات')
        : p != _b.text
        ? 'الكلمتان غير متطابقتين'
        : null;
    if (e != null) return setState(() => _error = e);
    if (p.isNotEmpty) Navigator.pop(context, p);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    Widget field(TextEditingController t, String label, String key) => TextField(
      key: ValueKey(key),
      controller: t,
      obscureText: true,
      decoration: InputDecoration(labelText: label),
      onSubmitted: (_) => _ok(),
    );
    return AlertDialog(
      backgroundColor: c.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: const Text('كلمة سر الاسترجاع', style: TextStyle(fontFamily: AppFonts.heading, fontSize: 18)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.isNew) Text(tx('اكتبها على ورقة واحفظها. إذا نسيتها فلن تُفتح النسخ.', 'اكتبها واحفظها في مكان آمن. إذا نسيتها فلن تُفتح النسخ.'), style: TextStyle(color: c.label, fontSize: 13)),
          const SizedBox(height: 10),
          field(_a, 'كلمة السر', 'bkPass1'),
          if (widget.isNew) ...[const SizedBox(height: 10), field(_b, 'مرة أخرى', 'bkPass2')],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_error!, style: TextStyle(color: c.danger, fontSize: 13)),
            ),
        ],
      ),
      actions: [
        Row(
          children: [
            Expanded(
              child: PillButton('إلغاء', kind: BtnKind.ghost, size: BtnSize.sm, onPressed: () => Navigator.pop(context)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: PillButton('تمام', key: const ValueKey('bkPassOk'), size: BtnSize.sm, onPressed: _ok),
            ),
          ],
        ),
      ],
    );
  }
}
