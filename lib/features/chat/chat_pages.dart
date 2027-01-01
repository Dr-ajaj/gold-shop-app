/// «المراسلة»: the people by branch, and one conversation.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/layout/adaptive.dart';
import 'package:gold_shop_app/core/layout/landscape.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/pieces/piece_form.dart' show piecePhotoPickerProvider;
import 'package:gold_shop_app/features/sales/widgets/ui.dart';
import 'package:gold_shop_app/features/support_chat/support_chat_page.dart';
import 'package:material_ui/material_ui.dart';

import 'chat_kit.dart';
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
  /// The conversation beside the list, on wide screens (desktop, a tablet or a
  /// phone held sideways); elsewhere each opens on its own page.
  String? _open;
  bool _panes = false;

  bool _isOpen(ChatContact p) => _panes && _open == p.id;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final all = ref.watch(chatContactsProvider).value ?? const <ChatContact>[];
    final groups = <String, List<ChatContact>>{};
    for (final p in all) {
      (groups[p.branch] ??= []).add(p);
    }
    ref.watch(landscapeProvider);
    final phone = isPhoneLandscape(context);
    _panes = phone || isDesktopLayout(context);
    final list = Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(backgroundColor: c.bg, title: Text(tr('المراسلة')), centerTitle: true),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // The owner (no branch) first.
          for (final branch in groups.keys.toList()..sort())
            GCard(
              title: branch.isEmpty ? null : branch,
              child: Column(
                children: [for (final p in groups[branch]!) Material(type: MaterialType.transparency, child: _row(context, p))],
              ),
            ),
        ],
      ),
    );
    if (!_panes) return list;
    final open = all.where(_isOpen).firstOrNull;
    return Scaffold(
      backgroundColor: c.bg,
      body: Row(
        children: [
          SizedBox(width: phone ? 300 : 380, child: list),
          VerticalDivider(width: 1, thickness: .5, color: c.line),
          Expanded(
            child: switch (open) {
              null => Center(child: Icon(Icons.forum_outlined, size: 56, color: c.line)),
              ChatContact(support: true) => const SupportChatPage(pane: true),
              final p => ChatPage(p.id, pane: true),
            },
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
      contentPadding: _panes ? const EdgeInsets.symmetric(horizontal: 10) : EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      selected: _isOpen(p),
      selectedTileColor: c.soft,
      leading: CircleAvatar(
        backgroundColor: _isOpen(p) ? c.card : c.soft,
        child: p.support
            ? Icon(Icons.support_agent_rounded, size: 21, color: c.primaryPress)
            : Text(
                p.name.characters.first,
                style: TextStyle(color: c.value, fontWeight: FontWeight.w700),
              ),
      ),
      title: Text(
        p.name,
        style: TextStyle(color: c.value, fontWeight: FontWeight.w700, fontSize: 15),
      ),
      subtitle: Text(
        p.support
            ? last!.summary
            : p.typing
            ? tr('{0}\nيكتب الآن…', [p.role.labelAr])
            : (last == null ? p.role.labelAr : '${p.role.labelAr}\n${last.summary}'),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: c.label, fontSize: 12, height: 1.6),
      ),
      trailing: closes == null
          ? (p.unread == 0 || _isOpen(p) ? null : Icon(Icons.circle, size: 9, color: c.danger))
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
      onTap: () async {
        if (_panes) {
          if (_open == 'support') ref.invalidate(supportContactProvider);
          return setState(() => _open = p.id);
        }
        await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => p.support ? const SupportChatPage() : ChatPage(p.id)));
        if (p.support) ref.invalidate(supportContactProvider);
      },
    );
  }
}

class ChatPage extends ConsumerStatefulWidget {
  const ChatPage(this.peer, {super.key, this.pane = false});
  final String peer;

  /// Beside the list: no way back of its own.
  final bool pane;
  @override
  ConsumerState<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends ConsumerState<ChatPage> with _Ticking {
  late final ChatService? _chat = ref.read(chatProvider);
  ChatItem? _reply;
  String? _selected;
  late final ChatTranslation? _translation = switch (ref.read(translatorProvider)) {
    final t? => ChatTranslation(t, items: _items)..addListener(_translate),
    null => null,
  };

  @override
  void initState() {
    super.initState();
    _chat?.focus(widget.peer);
  }

  /// Another person picked in the list beside it.
  @override
  void didUpdateWidget(ChatPage old) {
    super.didUpdateWidget(old);
    if (old.peer == widget.peer) return;
    _chat?.focus(widget.peer);
    _reply = null;
    _selected = null;
  }

  @override
  void dispose() {
    _chat?.focus(null);
    _translation?.dispose();
    super.dispose();
  }

  Future<bool> _send(String text, Uint8List? photo, SupportMedia? voice) async {
    await _chat!.send(widget.peer, text: text, photo: photo, voice: voice, replyTo: _reply?.id);
    if (mounted) setState(() => _reply = null);
    return true;
  }

  ChatItem _item(ChatMessage m) =>
      ChatItem(id: m.id, mine: m.mine, time: _hm(m.at), text: m.text, photo: m.photo, voice: m.voice, loading: m.loading, seen: m.mine ? m.seen : null, replyTo: m.replyTo);

  List<ChatItem> _items() => [
    for (final p in ref.read(chatContactsProvider).value ?? const <ChatContact>[])
      if (p.id == widget.peer)
        for (final m in p.messages) _item(m),
  ];

  Future<void> _translate() async {
    if (!mounted) return;
    setState(() {});
    try {
      await _translation?.fill(_items());
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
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
    if (p == null) {
      return Scaffold(
        backgroundColor: c.bg,
        appBar: AppBar(backgroundColor: c.bg, automaticallyImplyLeading: !widget.pane),
      );
    }
    ref.listen(chatContactsProvider, (_, _) => unawaited(_translate()));
    final items = [for (final m in p.messages) _item(m)], byId = {for (final i in items) i.id: i};
    if (p.unread > 0) WidgetsBinding.instance.addPostFrameCallback((_) => ref.read(chatProvider)?.markRead(p.id));
    final closes = p.closesAt;
    final rest = closes == null ? null : left(closes);
    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        backgroundColor: c.bg,
        automaticallyImplyLeading: !widget.pane,
        centerTitle: true,
        toolbarHeight: isPhoneLandscape(context) ? 56 : 72,
        actions: [if (_translation case final t?) TranslateButton(t)],
        title: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              p.name,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: c.value),
            ),
            Text(p.typing ? tr('يكتب الآن…') : [p.role.labelAr, if (p.branch.isNotEmpty) p.branch].join(' · '), style: TextStyle(fontSize: 12, color: p.typing ? c.ok : c.label)),
          ],
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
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
                  child: ListView(reverse: true, padding: const EdgeInsets.all(16), children: [if (p.typing) const _Typing(), for (final m in items.reversed) _bubble(m, byId[m.replyTo])]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: ChatComposer(
                    key: ValueKey('composer_${widget.peer}'),
                    name: 'chat',
                    maxLength: chatMaxLength,
                    recorder: ref.read(chatRecorderProvider),
                    onPickPhoto: _pick,
                    onTyping: () => _chat?.typing(widget.peer),
                    onSend: _send,
                    reply: _reply,
                    onCancelReply: () => setState(() => _reply = null),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _bubble(ChatItem m, ChatItem? answered) {
    final c = context.shop;
    return ChatBubble(
      key: ValueKey('msg_${m.id}'),
      m,
      color: m.mine ? c.soft : c.card,
      ink: c.value,
      border: c.line,
      answered: answered,
      translation: _translation,
      selected: _selected == m.id,
      onSelect: () => setState(() => _selected = _selected == m.id ? null : m.id),
      onReply: () => setState(() => (_reply = m, _selected = null)),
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
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: c.line, width: .5),
        ),
        child: Icon(Icons.more_horiz_rounded, color: c.label),
      ),
    );
  }
}
