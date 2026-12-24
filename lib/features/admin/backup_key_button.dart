/// «مفتاح فتح النسخ» (لوحة المطوّر): makes the developer's key pair on this
/// device. The private half is saved as a file here and never sent anywhere;
/// the public half is shown to be copied into the app.
library;

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/backup/backup_crypto.dart';
import 'package:material_ui/material_ui.dart';

import '../export/file_delivery.dart';
import '../settings/widgets/kit.dart';

class BackupKeyButton extends ConsumerWidget {
  const BackupKeyButton({super.key});

  Future<void> _make(BuildContext context, WidgetRef ref) async {
    final ok = await confirmDialog(
      context,
      title: 'مفتاح فتح النسخ',
      message: developerBackupKey.isEmpty
          ? 'سيُنشأ مفتاح جديد على هذا الجهاز. احفظ الملف في مكان آمن ولا ترسله لأحد: من يملك الملف يستطيع فتح نسخ جميع المحلات.'
          : 'يوجد مفتاح مركّب في التطبيق. المفتاح الجديد لا يفتح النسخ القديمة. هل تريد إنشاء مفتاح جديد؟',
      confirmLabel: 'اعمل المفتاح',
    );
    if (!ok) return;
    final key = await newDeveloperKey();
    final r = await ref.read(fileDeliveryProvider).deliver(bytes: utf8.encode(key.privateFile), filename: 'gold-developer-key.json', mime: 'application/json');
    if (!context.mounted) return;
    if (r.cancelled) return showToast(context, 'لم يُحفظ المفتاح');
    final c = context.shop;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('القسم العام', style: TextStyle(fontFamily: AppFonts.heading, fontSize: 18)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('انسخ هذا السطر وأرسله ليُركَّب في التطبيق. لا يفتح شيئاً وحده.'),
            const SizedBox(height: 10),
            SelectableText(key.publicKey, textDirection: TextDirection.ltr),
          ],
        ),
        actions: [
          PillButton('انسخ', block: true, size: BtnSize.sm, onPressed: () => Clipboard.setData(ClipboardData(text: key.publicKey))),
          const SizedBox(height: 8),
          PillButton('تمام', block: true, size: BtnSize.sm, kind: BtnKind.ghost, onPressed: () => Navigator.pop(ctx)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      PillButton('مفتاح فتح النسخ', key: const ValueKey('adminBackupKey'), kind: BtnKind.ghost, block: true, onPressed: () => _make(context, ref));
}
