/// «راسل الدعم» (2026-12-10): the shop owner's thread with the developer, or
/// (v182) an employee's own one after the developer wrote to them. Online only;
/// the developer answers from «قاعدة البيانات».
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../chat/chat_kit.dart';
import '../chat/chat_providers.dart';
import '../settings/domain/dates.dart';
import '../settings/widgets/kit.dart';

class SupportChatPage extends ConsumerStatefulWidget {
  const SupportChatPage({super.key, this.pane = false});

  /// Beside the list of «المراسلة»: no way back of its own.
  final bool pane;

  @override
  ConsumerState<SupportChatPage> createState() => _SupportChatPageState();
}

class _SupportChatPageState extends ConsumerState<SupportChatPage> {
  List<SupportMessage>? _msgs;
  String? _error;
  bool _loading = false;
  Timer? _poll;
  ChatItem? _reply;
  String? _selected;
  late final ChatTranslation? _translation = switch (ref.read(translatorProvider)) {
    final t? => ChatTranslation(t)..addListener(_translate),
    null => null,
  };

  @override
  void initState() {
    super.initState();
    _load();
    // Answers show up by themselves while the page is open.
    _poll = Timer.periodic(const Duration(seconds: 6), (_) => _load(quiet: true));
  }

  @override
  void dispose() {
    _poll?.cancel();
    _translation?.dispose();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    if (_loading) return;
    final svc = ref.read(supportChatProvider);
    if (svc == null) {
      setState(() => _error = tr('الميزة غير متوفرة في هذه النسخة'));
      return;
    }
    _loading = true;
    try {
      final m = await svc.thread();
      if (mounted) setState(() => (_msgs = m, _error = null));
      unawaited(_translate());
    } on DataException catch (e) {
      // What is on screen stays when one of the quiet refreshes fails.
      if (mounted && (!quiet || _msgs == null)) setState(() => _error = e.messageAr);
    } finally {
      _loading = false;
    }
  }

  Future<void> _translate() async {
    final t = _translation;
    if (t == null) return;
    if (mounted) setState(() {});
    try {
      await t.fill([for (final m in _msgs ?? const <SupportMessage>[]) _item(m)]);
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    }
  }

  Future<bool> _send(String text, Uint8List? photo, SupportMedia? voice) async {
    final media = voice ?? (photo == null ? null : SupportMedia.image(photo));
    await ref.read(supportChatProvider)!.send(text, media: media, replyTo: _reply?.id);
    if (mounted) setState(() => _reply = null);
    await _load();
    return true;
  }

  Future<Uint8List?> _pickPhoto() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 80);
    return file?.readAsBytes();
  }

  ChatItem _item(SupportMessage m) => ChatItem(
    id: m.id,
    mine: !m.fromDeveloper,
    time: hmOf(m.at),
    text: m.body,
    photo: m.media?.kind == SupportMediaKind.image ? m.media!.bytes : null,
    voice: m.media?.kind == SupportMediaKind.voice ? m.media : null,
    seen: m.fromDeveloper ? null : m.readAt != null,
    replyTo: m.replyTo,
  );

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final svc = ref.watch(supportChatProvider);
    final msgs = _msgs;
    final items = [for (final m in msgs ?? const <SupportMessage>[]) _item(m)];
    final byId = {for (final i in items) i.id: i};
    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        centerTitle: true,
        toolbarHeight: 60,
        scrolledUnderElevation: 0,
        shape: Border(bottom: BorderSide(color: c.line, width: .5)),
        leading: widget.pane ? null : IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: Icon(Icons.chevron_left, color: c.primaryPress)),
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(radius: 17, backgroundColor: c.soft, child: Icon(Icons.support_agent_rounded, size: 20, color: c.primaryPress)),
            const SizedBox(width: 10),
            Text(tr('الدعم الفني'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          ],
        ),
        actions: [
          if (_translation case final t?) TranslateButton(t) else IconButton(key: const ValueKey('supReload'), onPressed: _load, icon: Icon(Icons.refresh_rounded, color: c.label)),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              children: [
                Expanded(
                  child: _error != null
                      ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: c.danger))))
                      : msgs == null
                      ? const Center(child: CircularProgressIndicator())
                      : msgs.isEmpty
                      ? Center(child: Icon(Icons.forum_outlined, size: 56, color: c.line))
                      // Newest at the bottom, where the list opens.
                      : ListView.builder(
                          reverse: true,
                          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                          itemCount: msgs.length,
                          itemBuilder: (context, i) {
                            final n = msgs.length - 1 - i, m = items[n];
                            final day = ymdOf(msgs[n].at);
                            final first = n == 0 || ymdOf(msgs[n - 1].at) != day;
                            return Column(
                              key: ValueKey('msg_${m.id}'),
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (first)
                                  Center(
                                    child: Container(
                                      margin: const EdgeInsets.symmetric(vertical: 10),
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                      decoration: BoxDecoration(color: c.soft, borderRadius: BorderRadius.circular(12)),
                                      child: Text(day, style: TextStyle(color: c.label, fontSize: 11)),
                                    ),
                                  ),
                                ChatBubble(
                                  m,
                                  color: m.mine ? c.primary : c.card,
                                  ink: m.mine ? c.onPrimary : c.value,
                                  border: m.mine ? null : c.line,
                                  answered: byId[m.replyTo],
                                  translation: _translation,
                                  selected: _selected == m.id,
                                  onSelect: () => setState(() => _selected = _selected == m.id ? null : m.id),
                                  onReply: svc?.replies ?? false ? () => setState(() => (_reply = m, _selected = null)) : null,
                                ),
                              ],
                            );
                          },
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                  child: ChatComposer(
                    name: 'sup',
                    maxLength: supportMaxLength,
                    recorder: svc?.recorder,
                    onPickPhoto: svc?.recorder == null ? null : _pickPhoto,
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
}
