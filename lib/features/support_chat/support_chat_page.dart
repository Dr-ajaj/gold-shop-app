/// «راسل الدعم» (2026-12-10): the shop owner's thread with the developer.
/// Online only; the developer answers from «قاعدة البيانات».
library;

import 'dart:async';

import 'package:image_picker/image_picker.dart';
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
  SupportMedia? _photo;

  /// The recorder while recording.
  VoiceRecorder? _rec;
  Timer? _tick;
  Duration _length = Duration.zero;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tick?.cancel();
    _rec?.cancel();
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
    if ((body.isEmpty && _photo == null) || _busy) return;
    if (body.length > supportMaxLength) {
      showToast(context, tx('الرسالة طويلة جداً (الحد ${fCount(supportMaxLength)} حرف)', 'الرسالة طويلة جداً (الحد ${fCount(supportMaxLength)} حرف)'));
      return;
    }
    if (await _deliver(body, _photo)) {
      _text.clear();
      if (mounted) setState(() => _photo = null);
    }
  }

  Future<bool> _deliver(String body, SupportMedia? media) async {
    setState(() => _busy = true);
    try {
      await ref.read(supportChatProvider)!.send(body, media: media);
      await _load();
      return true;
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickPhoto() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 80);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (mounted) setState(() => _photo = SupportMedia.image(bytes));
  }

  Future<void> _record(VoiceRecorder rec) async {
    await rec.start();
    if (!mounted) return;
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() => _length += const Duration(seconds: 1)));
    setState(() => (_rec = rec, _length = Duration.zero));
  }

  Future<void> _endRecording({required bool send}) async {
    final rec = _rec;
    if (rec == null) return;
    _tick?.cancel();
    setState(() => _rec = null);
    if (!send) return rec.cancel();
    await _deliver('', await rec.stop());
  }

  Widget _actions(BuildContext context) {
    final c = context.shop;
    final rec = ref.watch(supportChatProvider)?.recorder;
    if (_rec != null) {
      return Row(
        children: [
          IconButton(key: const ValueKey('supRecCancel'), onPressed: () => _endRecording(send: false), icon: Icon(Icons.delete_outline, color: c.danger)),
          Icon(Icons.circle, size: 10, color: c.danger),
          const SizedBox(width: 6),
          Text(clockOf(_length), style: TextStyle(color: c.value)),
          const SizedBox(width: 12),
          Expanded(child: PillButton('إرسال', key: const ValueKey('supRecSend'), block: true, onPressed: _busy ? null : () => _endRecording(send: true))),
        ],
      );
    }
    final send = PillButton('إرسال', key: const ValueKey('supSend'), block: true, onPressed: _busy ? null : _send);
    if (rec == null) return send;
    return Row(
      children: [
        IconButton(key: const ValueKey('supPhoto'), onPressed: _busy ? null : _pickPhoto, icon: Icon(Icons.add_photo_alternate_outlined, color: c.primaryPress)),
        IconButton(key: const ValueKey('supMic'), onPressed: _busy ? null : () => _record(rec), icon: Icon(Icons.mic_none_rounded, color: c.primaryPress)),
        const SizedBox(width: 6),
        Expanded(child: send),
      ],
    );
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
                if (_photo case final p?) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Stack(
                      children: [
                        ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.memory(p.bytes, width: 76, height: 120, fit: BoxFit.cover, alignment: Alignment.topCenter)),
                        PositionedDirectional(
                          top: 3,
                          end: 3,
                          child: GestureDetector(
                            key: const ValueKey('supPhotoRemove'),
                            onTap: () => setState(() => _photo = null),
                            child: CircleAvatar(radius: 9, backgroundColor: c.value, child: Icon(Icons.close, size: 12, color: c.bg)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                _actions(context),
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
            if (m.media case final a?) ...[
              if (a.kind == SupportMediaKind.image)
                ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.memory(a.bytes, width: 180, fit: BoxFit.cover))
              else
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.play_arrow_rounded, color: c.primaryPress),
                    const SizedBox(width: 4),
                    Container(width: 110, height: 3, color: c.line),
                    const SizedBox(width: 8),
                    Text(clockOf(a.length), style: TextStyle(color: c.label, fontSize: 12)),
                  ],
                ),
            ],
            if (m.body.isNotEmpty) Text(m.body, style: TextStyle(color: c.value)),
            const SizedBox(height: 4),
            Text('${ymdOf(m.at)} · ${hmOf(m.at)}', style: TextStyle(color: c.label, fontSize: 11)),
          ],
        ),
      ),
    );
  }
}

/// «0:07», «12:40».
String clockOf(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
