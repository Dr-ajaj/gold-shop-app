/// «النسخة اليومية على الجهاز»: turn it on with a recovery password, see the
/// kept copies, check one opens, and save a copy outside the app.
library;

import 'dart:convert';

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

/// Asks for a saved copy; null = nothing chosen.
final backupFilePickProvider = Provider<Future<String?> Function()>((ref) => () async {
  final f = await openFile();
  if (f == null) return null;
  try {
    return await f.readAsString();
  } catch (_) {
    return ''; // not text: not a copy
  }
});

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

  /// Opens a copy with the password; says why when it does not open.
  Future<OpenedBackup?> _open(Future<String> Function() file) async {
    final pass = await _askPassword(context, isNew: false);
    if (pass == null) return null;
    OpenedBackup? opened;
    await _run(() async {
      try {
        opened = await openBackup(await file(), pass);
        return null;
      } on BackupException catch (e) {
        return switch (e.error) {
          BackupError.wrongPassword => 'كلمة السر غير صحيحة',
          BackupError.notABackup => 'هذا الملف ليس نسخة محفوظة',
          BackupError.damaged => 'هذه النسخة تالفة',
        };
      }
    });
    return mounted ? opened : null;
  }

  /// Shows what is inside a copy; [action] = the button that goes on with it.
  Future<bool> _contents(OpenedBackup o, {required String title, String? action}) async {
    final c = context.shop;
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(title, style: const TextStyle(fontFamily: AppFonts.heading, fontSize: 18)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (action != null) KvRow('تاريخ النسخة', _when(o.at.toLocal())),
            for (final (label, table) in [
              ('المبيعات', 'sales'),
              ('المشتريات', 'purchases'),
              (tx('الزبائن', 'العملاء'), 'customers'),
              (tx('المصاريف', 'المصروفات'), 'expenses'),
              ('المستحقات', 'customer_debts'),
              ('إغلاقات الصندوق', 'cash_closes'),
              if (action != null && o.count('display_pieces') > 0) ('المعروضات', 'display_pieces'),
            ])
              KvRow(label, '${o.count(table)}'),
          ],
        ),
        actions: [
          if (action == null)
            PillButton('تمام', block: true, size: BtnSize.sm, onPressed: () => Navigator.pop(ctx))
          else
            Row(
              children: [
                Expanded(child: PillButton('إلغاء', kind: BtnKind.ghost, size: BtnSize.sm, onPressed: () => Navigator.pop(ctx, false))),
                const SizedBox(width: 10),
                Expanded(child: PillButton(action, key: const ValueKey('bkRestoreOk'), size: BtnSize.sm, onPressed: () => Navigator.pop(ctx, true))),
              ],
            ),
        ],
      ),
    );
    return r ?? false;
  }

  Future<void> _check(BackupCopy copy) async {
    final o = await _open(() async => (await _backup.read(copy.name))!);
    if (o != null && mounted) await _contents(o, title: tx('النسخة سليمة ✓', 'النسخة سليمة ✓'));
  }

  /// A new, empty shop: puts a saved copy back.
  Future<void> _restore(ShopRestore restore) async {
    final file = await ref.read(backupFilePickProvider)();
    if (file == null || !mounted) return;
    final o = await _open(() async => file);
    if (o == null || !mounted) return;
    if (!await _contents(o, title: 'محتوى النسخة', action: 'استرجاع') || !mounted) return;
    await _run(() async {
      try {
        await restore.run(o);
        return 'تم استرجاع البيانات ✓';
      } on DataException catch (e) {
        return e.messageAr;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final s = _status;
    final note = TextStyle(color: c.label, fontSize: 13);
    ref.watch(syncStateProvider); // an empty shop is known after the first sync
    final restore = ref.watch(shopRestoreProvider);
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
          if (restore != null && restore.available()) ...[
            const SizedBox(height: 8),
            PillButton('استرجاع نسخة محفوظة', key: const ValueKey('bkRestore'), kind: BtnKind.ghost, block: true, onPressed: _busy ? null : () => _restore(restore)),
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
