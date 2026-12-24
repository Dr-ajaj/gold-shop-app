/// «راسل الدعم» (2026-12-10): the shop owner's thread with the developer.
/// Online only; the developer answers from «قاعدة البيانات».
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/domain/dates.dart';
import '../settings/widgets/kit.dart';

class SupportChatPage extends ConsumerStatefulWidget {
  const SupportChatPage({super.key});

  @override
  ConsumerState<SupportChatPage> createState() => _SupportChatPageState();
}

class _SupportChatPageState extends ConsumerState<SupportChatPage> {
  final _text = TextEditingController();
  List<SupportMessage>? _msgs;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final svc = ref.read(supportChatProvider);
    if (svc == null) {
      setState(() => _error = tx('الميزة غير متوفرة في هذه النسخة', 'الميزة غير متوفرة في هذه النسخة'));
      return;
    }
    try {
      final m = await svc.thread();
      if (mounted) setState(() => (_msgs = m, _error = null));
    } on DataException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
    }
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty || _busy) return;
    if (body.length > supportMaxLength) {
      showToast(context, tx('الرسالة طويلة جداً (الحد ${fCount(supportMaxLength)} حرف)', 'الرسالة طويلة جداً (الحد ${fCount(supportMaxLength)} حرف)'));
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(supportChatProvider)!.send(body);
      _text.clear();
      await _load();
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final msgs = _msgs;
    return SubPage(
      title: tx('راسل الدعم', 'مراسلة الدعم'),
      actions: [IconButton(key: const ValueKey('supReload'), onPressed: _busy ? null : _load, icon: Icon(Icons.refresh, color: c.primaryPress))],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tx('اكتب مشكلتك أو طلبك، وسيرد عليك المطوّر هنا. تصل الرسائل عند توفر الاتصال بالإنترنت فقط.', 'اكتب مشكلتك أو طلبك، وسيرد عليك المطوّر هنا. تصل الرسائل عند توفر الاتصال بالإنترنت فقط.'),
              style: TextStyle(color: c.label, fontSize: 13)),
          const SizedBox(height: 12),
          if (_error != null)
            ShopCard(child: Text(_error!, style: TextStyle(color: c.danger)))
          else if (msgs == null)
            const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
          else if (msgs.isEmpty)
            ShopCard(child: Text(tx('لا توجد رسائل بعد.', 'لا توجد رسائل بعد.'), style: TextStyle(color: c.label)))
          else
            for (final m in msgs) _Bubble(m),
          const SizedBox(height: 12),
          ShopCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: const ValueKey('supText'),
                  controller: _text,
                  minLines: 2,
                  maxLines: 6,
                  maxLength: supportMaxLength,
                  decoration: const InputDecoration(hintText: 'اكتب رسالتك…', counterText: ''),
                ),
                const SizedBox(height: 10),
                PillButton('إرسال', key: const ValueKey('supSend'), block: true, onPressed: _busy ? null : _send),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.m);
  final SupportMessage m;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final mine = !m.fromDeveloper;
    return Align(
      // RTL: the owner's own messages on the start (right) side.
      alignment: mine ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
        decoration: BoxDecoration(
          color: mine ? c.soft : c.card,
          border: Border.all(color: mine ? c.line : c.primary, width: mine ? .5 : 1),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!mine) Text('المطوّر', style: TextStyle(color: c.primaryPress, fontSize: 12, fontWeight: FontWeight.w700)),
            Text(m.body, style: TextStyle(color: c.value)),
            const SizedBox(height: 4),
            Text('${ymdOf(m.at)} · ${hmOf(m.at)}', style: TextStyle(color: c.label, fontSize: 11)),
          ],
        ),
      ),
    );
  }
}
