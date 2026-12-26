/// «النسخة الاحتياطية»: the copy the device keeps every day by itself, one
/// button that makes a copy now as one file (PDF, Excel, Word and the part a
/// restore reads), and putting a copy back on an empty shop.
library;

import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/backup/backup_crypto.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/widgets/kit.dart';
import 'backup_files.dart';

String _when(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}  ${two(d.hour)}:${two(d.minute)}';
}

/// Asks for a saved file; null = nothing chosen.
final backupFilePickProvider = Provider<Future<Uint8List?> Function()>((ref) => () async => (await openFile())?.readAsBytes());

class BackupCard extends ConsumerStatefulWidget {
  const BackupCard({super.key, required this.download, this.device});

  /// Makes the file and hands it over; returns the line to show.
  final Future<String> Function() download;

  /// The daily copy of this device; null = the file alone (developer).
  final DeviceBackup? device;

  @override
  ConsumerState<BackupCard> createState() => _BackupCardState();
}

class _BackupCardState extends ConsumerState<BackupCard> {
  BackupStatus? _status;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await widget.device?.status();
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

  /// A copy now. The first time it asks for the recovery password, which also
  /// starts the daily copy.
  Future<void> _now() async {
    final d = widget.device, s = _status;
    if (d != null && s != null && !s.enabled) {
      final pass = await _askPassword(context, isNew: true);
      if (pass == null || !mounted) return;
      await _run(() async {
        await d.enable(pass);
        return widget.download();
      });
    } else {
      await _run(widget.download);
    }
  }

  Future<void> _password() async {
    final pass = await _askPassword(context, isNew: true);
    if (pass == null) return;
    await _run(() async {
      await widget.device!.enable(pass);
      return tx('حُفظت كلمة السر ✓', 'تم حفظ كلمة السر ✓');
    });
  }

  /// Where the copy comes from: the days kept on this device, or a saved file.
  Future<void> _restore() async {
    final d = widget.device!, copies = _status?.copies ?? const <BackupCopy>[];
    var from = 'file';
    if (copies.isNotEmpty) {
      final r = await showShopSheet<String>(
        context,
        (ctx) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetTitle(tr('اختر النسخة')),
            ListCard(children: [ListRow(key: const ValueKey('bkFromFile'), leading: const IconBox(Icons.folder_open_outlined), title: tr('ملف محفوظ'), onTap: () => Navigator.pop(ctx, 'file'))]),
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
      text = restoreFileIn(bytes);
    } else {
      text = await d.read(from);
    }
    if (!mounted) return;
    if (text == null) return showToast(context, tr('لا توجد في هذا الملف نسخة للاسترجاع'));
    final o = await _open(text);
    if (o == null || !mounted) return;
    final restore = ref.read(shopRestoreProvider);
    final can = restore?.available() ?? false;
    if (!await _contents(o, can) || !can || !mounted) return;
    await _run(() async {
      await restore!.run(o);
      return tr('تم استرجاع البيانات ✓');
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
          BackupError.wrongPassword => tr('كلمة السر غير صحيحة'),
          BackupError.notABackup => tr('لا توجد في هذا الملف نسخة للاسترجاع'),
          BackupError.damaged => tr('هذه النسخة تالفة'),
        };
      }
    });
    return mounted ? opened : null;
  }

  /// Shows what is inside a copy. True = put it back.
  Future<bool> _contents(OpenedBackup o, bool can) async {
    final c = context.shop;
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(tr('محتوى النسخة'), style: TextStyle(fontFamily: AppFonts.heading, fontSize: 18)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KvRow(tr('تاريخ النسخة'), _when(o.at.toLocal())),
            for (final (label, table) in [
              (tr('المبيعات'), 'sales'),
              (tr('المشتريات'), 'purchases'),
              (tx('الزبائن', 'العملاء'), 'customers'),
              (tx('المصاريف', 'المصروفات'), 'expenses'),
              (tr('المستحقات'), 'customer_debts'),
              (tr('إغلاقات الصندوق'), 'cash_closes'),
              if (o.count('display_pieces') > 0) (tr('المعروضات'), 'display_pieces'),
            ])
              KvRow(label, '${o.count(table)}'),
            if (!can)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(tr('الاسترجاع متاح لمحل فارغ فقط، حتى لا تختلط البيانات.'), style: TextStyle(color: c.label, fontSize: 13)),
              ),
          ],
        ),
        actions: [
          if (!can)
            PillButton(tr('تمام'), block: true, size: BtnSize.sm, onPressed: () => Navigator.pop(ctx, false))
          else
            Row(
              children: [
                Expanded(child: PillButton(tr('إلغاء'), kind: BtnKind.ghost, size: BtnSize.sm, onPressed: () => Navigator.pop(ctx, false))),
                const SizedBox(width: 10),
                Expanded(child: PillButton(tr('استرجاع'), key: const ValueKey('bkRestoreOk'), size: BtnSize.sm, onPressed: () => Navigator.pop(ctx, true))),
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
    final s = _status, device = widget.device != null;
    final note = TextStyle(color: c.label, fontSize: 13);
    return ShopCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardTitle(tr('النسخة الاحتياطية')),
          Text(
            !device
                ? tx('ملف واحد فيه كل التفاصيل بثلاث صيغ:', 'ملف واحد يضم جميع التفاصيل بثلاث صيغ:')
                : s?.enabled ?? false
                ? tr('نسخة تلقائية كل يوم على هذا الجهاز، ونحتفظ بآخر 7 أيام. «نسخة الآن» ملف واحد يضم:')
                : tr('ملف واحد يضم جميع التفاصيل، وتبدأ معه نسخة تلقائية كل يوم على هذا الجهاز:'),
            style: note,
          ),
          Text(device ? tr('PDF · Excel · Word · ملف الاسترجاع') : 'PDF · Excel · Word', textAlign: TextAlign.start, style: TextStyle(color: c.value, fontSize: 13, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          if (device && s == null)
            const Center(child: CircularProgressIndicator())
          else ...[
            if (s != null && s.enabled) ...[
              KvRow(tr('آخر نسخة'), s.copies.isEmpty ? '—' : _when(s.copies.first.at)),
              KvRow(tr('النسخ المحفوظة'), '${s.copies.length}'),
              KvRow(tr('آخر حفظ كملف'), s.lastExport == null ? '—' : _when(s.lastExport!)),
              if (s.exportDue(DateTime.now())) ...[
                const SizedBox(height: 8),
                Text(
                  tx('احفظ نسخة خارج التطبيق: إذا حُذف التطبيق أو تعطّل الجهاز ضاعت النسخ معه.', 'احفظ نسخة خارج التطبيق: إذا حُذف التطبيق أو تعطّل الجهاز فُقدت النسخ معه.'),
                  style: TextStyle(color: c.primaryPress, fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ],
              const SizedBox(height: 10),
            ],
            PillButton(tr('نسخة الآن'), key: const ValueKey('stBackup'), block: true, onPressed: _busy ? null : _now),
            if (device) ...[
              const SizedBox(height: 8),
              PillButton(tr('استرجاع نسخة'), key: const ValueKey('bkRestore'), kind: BtnKind.ghost, block: true, onPressed: _busy ? null : _restore),
              if (s!.enabled) ...[
                const SizedBox(height: 8),
                PillButton(tr('تغيير كلمة سر الاسترجاع'), key: const ValueKey('bkPassword'), kind: BtnKind.ghost, block: true, onPressed: _busy ? null : _password),
              ],
            ],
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
        ? tr('الكلمتان غير متطابقتين')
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
      title: Text(tr('كلمة سر الاسترجاع'), style: TextStyle(fontFamily: AppFonts.heading, fontSize: 18)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.isNew) Text(tx('اكتبها على ورقة واحفظها. إذا نسيتها فلن تُفتح النسخ.', 'اكتبها واحفظها في مكان آمن. إذا نسيتها فلن تُفتح النسخ.'), style: TextStyle(color: c.label, fontSize: 13)),
          const SizedBox(height: 10),
          field(_a, tr('كلمة السر'), 'bkPass1'),
          if (widget.isNew) ...[const SizedBox(height: 10), field(_b, tr('مرة أخرى'), 'bkPass2')],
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
              child: PillButton(tr('إلغاء'), kind: BtnKind.ghost, size: BtnSize.sm, onPressed: () => Navigator.pop(context)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: PillButton(tr('تمام'), key: const ValueKey('bkPassOk'), size: BtnSize.sm, onPressed: _ok),
            ),
          ],
        ),
      ],
    );
  }
}
