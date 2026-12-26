/// «المراسلة»: the people by branch, and one conversation.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/pieces/piece_form.dart' show piecePhotoPickerProvider;
import 'package:gold_shop_app/features/sales/widgets/ui.dart';
import 'package:gold_shop_app/features/support_chat/support_chat_page.dart' show PendingPhoto, VoiceBar, clockOf;
import 'package:material_ui/material_ui.dart';

import 'chat_providers.dart';

/// Rebuilds its subtree every minute so the countdowns move, and drops what
/// has run out.
mixin _Ticking<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      ref.read(chatProvider)?.purge();
      setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Duration left(DateTime closesAt) => closesAt.difference(ref.read(clockProvider).now());
}

String _two(int n) => '$n'.padLeft(2, '0');
String _hm(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';

class ChatListPage extends ConsumerStatefulWidget {
  const ChatListPage({super.key});
  @override
  ConsumerState<ChatListPage> createState() => _ChatListPageState();
}

class _ChatListPageState extends ConsumerState<ChatListPage> with _Ticking {
  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final all = ref.watch(chatContactsProvider).value ?? const <ChatContact>[];
    final groups = <String, List<ChatContact>>{};
    for (final p in all) {
      (groups[p.branch] ??= []).add(p);
    }
    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(backgroundColor: c.bg, title: Text(tr('المراسلة')), centerTitle: true),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // The owner (no branch) first.
          for (final branch in groups.keys.toList()..sort())
            GCard(
              title: branch.isEmpty ? null : branch,
              child: Column(children: [for (final p in groups[branch]!) Material(type: MaterialType.transparency, child: _row(context, p))]),
            ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, ChatContact p) {
    final c = context.shop;
    final last = p.last, closes = p.closesAt;
    return ListTile(
      key: ValueKey('chat_${p.id}'),
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        backgroundColor: c.soft,
        child: Text(p.name.characters.first, style: TextStyle(color: c.value, fontWeight: FontWeight.w700)),
      ),
      title: Text(p.name, style: TextStyle(color: c.value, fontWeight: FontWeight.w700, fontSize: 15)),
      subtitle: Text(
        p.typing ? tr('{0}\nيكتب الآن…', [p.role.labelAr]) : (last == null ? p.role.labelAr : '${p.role.labelAr}\n${last.summary}'),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: c.label, fontSize: 12, height: 1.6),
      ),
      trailing: closes == null
          ? null
          : Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.timer_outlined, size: 13, color: c.label),
                    const SizedBox(width: 3),
                    Text(tr('{0} س', [left(closes).inHours]), style: TextStyle(fontSize: 12, color: c.label)),
                  ],
                ),
                const SizedBox(height: 4),
                Icon(Icons.circle, size: 9, color: p.unread > 0 ? c.danger : Colors.transparent),
              ],
            ),
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ChatPage(p.id))),
    );
  }
}

class ChatPage extends ConsumerStatefulWidget {
  const ChatPage(this.peer, {super.key});
  final String peer;
  @override
  ConsumerState<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends ConsumerState<ChatPage> with _Ticking {
  final _text = TextEditingController();
  late final ChatService? _chat = ref.read(chatProvider);

  @override
  void initState() {
    super.initState();
    _chat?.focus(widget.peer);
  }

  bool _busy = false;

  /// The picture waiting to be sent with its words.
  Uint8List? _photo;

  /// The microphone while recording, and the seconds so far.
  VoiceRecorder? _mic;
  Timer? _seconds;
  int _recorded = 0;

  Future<void> _record() async {
    final mic = ref.read(chatRecorderProvider);
    setState(() => _busy = true);
    try {
      await mic.start();
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
      return;
    } on Exception {
      if (mounted) showToast(context, tr('تعذّر التسجيل، حاول مرة أخرى'));
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return mic.cancel();
    _seconds = Timer.periodic(const Duration(seconds: 1), (_) => setState(() => _recorded++));
    setState(() => (_mic = mic, _recorded = 0));
  }

  Future<void> _stopRecording({required bool send}) async {
    final mic = _mic;
    if (mic == null) return;
    _seconds?.cancel();
    setState(() => _mic = null);
    try {
      if (!send) return await mic.cancel();
      final voice = await mic.stop();
      // As in WhatsApp: the picture with its words, then the recording.
      await _send();
      await _chat!.send(widget.peer, voice: voice);
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    } on Exception {
      if (mounted) showToast(context, tr('تعذّر الإرسال'));
    }
  }

  @override
  void dispose() {
    _chat?.focus(null);
    _seconds?.cancel();
    _mic?.cancel();
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final photo = _photo;
    if (_busy || (photo == null && _text.text.trim().isEmpty)) return;
    setState(() => _busy = true);
    try {
      await _chat!.send(widget.peer, text: _text.text, photo: photo);
      _text.clear();
      _photo = null;
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    } on Exception {
      if (mounted) showToast(context, tr('تعذّر الإرسال'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickPhoto() async {
    try {
      final bytes = await _pick();
      if (bytes != null && mounted) setState(() => _photo = bytes);
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    } on Exception {
      if (mounted) showToast(context, tr('تعذّر فتح الصورة'));
    }
  }

  Widget _composer(BuildContext context) {
    final c = context.shop;
    return Row(
      children: [
        IconButton(tooltip: tr('صورة'), onPressed: _busy ? null : _pickPhoto, icon: Icon(Icons.photo_camera_outlined, color: c.value)),
        Expanded(
          child: TextField(
            key: const ValueKey('chatText'),
            controller: _text,
            minLines: 1,
            maxLines: 4,
            maxLength: chatMaxLength,
            onChanged: (v) {
              if (v.trim().isNotEmpty) _chat?.typing(widget.peer);
            },
            decoration: InputDecoration(hintText: _photo == null ? tr('اكتب رسالتك…') : tr('أضف تعليقاً…'), counterText: ''),
          ),
        ),
        // The microphone alone while there is nothing to send; beside «إرسال»
        // after that.
        ValueListenableBuilder(
          valueListenable: _text,
          builder: (_, value, _) {
            final empty = value.text.trim().isEmpty && _photo == null;
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!empty) IconButton(key: const ValueKey('chatMicBeside'), tooltip: tr('رسالة صوتية'), onPressed: _busy ? null : _record, icon: Icon(Icons.mic_none_rounded, color: c.value)),
                const SizedBox(width: 8),
                _round(
                  context,
                  key: ValueKey(empty ? 'chatMic' : 'chatSend'),
                  tooltip: empty ? tr('رسالة صوتية') : tr('إرسال'),
                  icon: empty ? Icons.mic_none_rounded : Icons.send_rounded,
                  onPressed: _busy ? null : (empty ? _record : _send),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _recording(BuildContext context, int seconds) {
    final c = context.shop;
    return Row(
      children: [
        IconButton(key: const ValueKey('chatDiscard'), tooltip: tr('حذف'), onPressed: () => _stopRecording(send: false), icon: Icon(Icons.delete_outline, color: c.danger)),
        Expanded(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.circle, size: 10, color: c.danger),
              const SizedBox(width: 8),
              Text(clockOf(Duration(seconds: seconds)), textDirection: TextDirection.ltr, style: TextStyle(fontSize: 16, color: c.value)),
            ],
          ),
        ),
        _round(context, key: const ValueKey('chatSendVoice'), tooltip: tr('إرسال'), icon: Icons.send_rounded, onPressed: () => _stopRecording(send: true)),
      ],
    );
  }

  Widget _round(BuildContext context, {required Key key, required String tooltip, required IconData icon, VoidCallback? onPressed}) => IconButton.filled(
    key: key,
    tooltip: tooltip,
    onPressed: onPressed,
    icon: Icon(icon),
    style: IconButton.styleFrom(backgroundColor: context.shop.primary, foregroundColor: context.shop.onPrimary),
  );

  Future<Uint8List?> _pick() async {
    final camera = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: context.shop.card,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(leading: const Icon(Icons.photo_camera_outlined), title: Text(tr('الكاميرا')), onTap: () => Navigator.pop(ctx, true)),
            ListTile(leading: const Icon(Icons.photo_outlined), title: Text(tr('المعرض')), onTap: () => Navigator.pop(ctx, false)),
          ],
        ),
      ),
    );
    return camera == null ? null : ref.read(piecePhotoPickerProvider)(camera: camera);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final p = (ref.watch(chatContactsProvider).value ?? const <ChatContact>[]).where((x) => x.id == widget.peer).firstOrNull;
    if (p == null) return Scaffold(backgroundColor: c.bg, appBar: AppBar(backgroundColor: c.bg));
    if (p.unread > 0) WidgetsBinding.instance.addPostFrameCallback((_) => ref.read(chatProvider)?.markRead(p.id));
    final closes = p.closesAt;
    final rest = closes == null ? null : left(closes);
    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        backgroundColor: c.bg,
        centerTitle: true,
        toolbarHeight: 72,
        title: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(p.name, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: c.value)),
            Text(
              p.typing ? tr('يكتب الآن…') : [p.role.labelAr, if (p.branch.isNotEmpty) p.branch].join(' · '),
              style: TextStyle(fontSize: 12, color: p.typing ? c.ok : c.label),
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (rest != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                decoration: BoxDecoration(color: c.soft, borderRadius: BorderRadius.circular(999)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.timer_outlined, size: 14, color: c.label),
                    const SizedBox(width: 6),
                    Text(tr('تُغلق خلال {0}:{1}', [_two(rest.inHours), _two(rest.inMinutes % 60)]), style: TextStyle(fontSize: 12, color: c.value)),
                  ],
                ),
              ),
            Expanded(
              // Newest at the bottom, where the list starts.
              child: ListView(
                reverse: true,
                padding: const EdgeInsets.all(16),
                children: [if (p.typing) const _Typing(), for (final m in p.messages.reversed) _Bubble(m)],
              ),
            ),
            if (_photo case final p?) Padding(padding: const EdgeInsets.only(bottom: 8), child: PendingPhoto(p, key: const ValueKey('chatPending'), onRemove: () => setState(() => _photo = null))),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: _mic == null ? _composer(context) : _recording(context, _recorded),
            ),
          ],
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.m);
  final ChatMessage m;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final photo = m.photo;
    return Align(
      alignment: m.mine ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 290),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
        decoration: BoxDecoration(
          color: m.mine ? c.soft : c.card,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: c.line, width: .5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (m.loading) Padding(padding: const EdgeInsets.all(8), child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2, color: c.label))),
            if (photo != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.memory(photo, width: 220, fit: BoxFit.cover, gaplessPlayback: true)),
              ),
            if (m.text.isNotEmpty) Text(m.text, style: TextStyle(fontSize: 15, color: c.value, height: 1.6)),
            if (m.voice case final v?) VoiceBar(v, ink: c.value),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_hm(m.at), style: TextStyle(fontSize: 11, color: c.label)),
                if (m.mine) ...[
                  const SizedBox(width: 4),
                  Icon(m.seen ? Icons.done_all_rounded : Icons.done_rounded, size: 14, color: m.seen ? c.ok : c.label, semanticLabel: m.seen ? tr('قُرئت') : tr('أُرسلت')),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Three dots where the next message will be.
class _Typing extends StatelessWidget {
  const _Typing();

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: Container(
        key: const ValueKey('typing'),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: c.line, width: .5)),
        child: Icon(Icons.more_horiz_rounded, color: c.label),
      ),
    );
  }
}
