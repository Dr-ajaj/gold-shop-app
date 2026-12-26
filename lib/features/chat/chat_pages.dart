/// «المراسلة»: the people by branch, and one conversation.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/pieces/piece_form.dart' show piecePhotoPickerProvider;
import 'package:gold_shop_app/features/sales/widgets/ui.dart';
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
      appBar: AppBar(backgroundColor: c.bg, title: const Text('المراسلة'), centerTitle: true),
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
        last == null ? p.role.labelAr : '${p.role.labelAr}\n${last.text.isEmpty ? 'صورة' : last.text}',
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
                    Text('${left(closes).inHours} س', style: TextStyle(fontSize: 12, color: c.label)),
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
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send({bool photo = false}) async {
    if (_busy || (!photo && _text.text.trim().isEmpty)) return;
    setState(() => _busy = true);
    try {
      final bytes = photo ? await _pick() : null;
      if (photo && bytes == null) return;
      await ref.read(chatProvider)!.send(widget.peer, text: photo ? '' : _text.text, photo: bytes);
      if (!photo) _text.clear();
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    } on Exception {
      if (mounted) showToast(context, 'تعذّر الإرسال');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<Uint8List?> _pick() async {
    final camera = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: context.shop.card,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('الكاميرا'), onTap: () => Navigator.pop(ctx, true)),
            ListTile(leading: const Icon(Icons.photo_outlined), title: const Text('المعرض'), onTap: () => Navigator.pop(ctx, false)),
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
            Text([p.role.labelAr, if (p.branch.isNotEmpty) p.branch].join(' · '), style: TextStyle(fontSize: 12, color: c.label)),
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
                    Text('تُغلق خلال ${_two(rest.inHours)}:${_two(rest.inMinutes % 60)}', style: TextStyle(fontSize: 12, color: c.value)),
                  ],
                ),
              ),
            Expanded(
              // Newest at the bottom, where the list starts.
              child: ListView(
                reverse: true,
                padding: const EdgeInsets.all(16),
                children: [for (final m in p.messages.reversed) _Bubble(m)],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Row(
                children: [
                  IconButton(tooltip: 'صورة', onPressed: _busy ? null : () => _send(photo: true), icon: Icon(Icons.photo_camera_outlined, color: c.value)),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('chatText'),
                      controller: _text,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: chatMaxLength,
                      decoration: const InputDecoration(hintText: 'اكتب رسالتك…', counterText: ''),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    key: const ValueKey('chatSend'),
                    tooltip: 'إرسال',
                    onPressed: _busy ? null : _send,
                    icon: const Icon(Icons.send_rounded),
                    style: IconButton.styleFrom(backgroundColor: c.primary, foregroundColor: c.onPrimary),
                  ),
                ],
              ),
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
        constraints: const BoxConstraints(maxWidth: 260),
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
            if (photo != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.memory(photo, width: 220, fit: BoxFit.cover, gaplessPlayback: true)),
              ),
            if (m.text.isNotEmpty) Text(m.text, style: TextStyle(fontSize: 15, color: c.value, height: 1.6)),
            Text(_hm(m.at), style: TextStyle(fontSize: 11, color: c.label)),
          ],
        ),
      ),
    );
  }
}
